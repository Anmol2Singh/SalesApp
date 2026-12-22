// lib/core/widgets/export_preview_dialog.dart

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../services/excel_file.dart';
import 'excel_preview_table.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../theme/app_theme.dart';
import '../utils/file_folder_helper.dart';

class ExportPreviewDialog extends StatefulWidget {
  final String title;
  final String fileName;
  final List<String> headers;
  final List<List<String>> rows;
  final List<int> fileBytes;

  const ExportPreviewDialog({
    super.key,
    required this.title,
    required this.fileName,
    required this.headers,
    required this.rows,
    required this.fileBytes,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String fileName,
    required List<String> headers,
    required List<List<String>> rows,
    required List<int> fileBytes,
  }) {
    return showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ExportPreviewDialog(
        title: title,
        fileName: fileName,
        headers: headers,
        rows: rows,
        fileBytes: fileBytes,
      ),
    );
  }

  @override
  State<ExportPreviewDialog> createState() => _ExportPreviewDialogState();
}

class _ExportPreviewDialogState extends State<ExportPreviewDialog> {
  String get title => widget.title;
  String get fileName => widget.fileName;
  List<String> get headers => widget.headers;
  List<List<String>> get rows => widget.rows;
  List<int> get fileBytes => widget.fileBytes;
  bool _busy = false;

  Future<void> _run(Future<void> Function(BuildContext) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(context);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Could not export file. Please try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareFile(BuildContext context) =>
      ExcelFile.share(context, fileName, Uint8List.fromList(fileBytes));

  Future<void> _downloadFile(BuildContext context) async {
    final safeName = ExcelFile.safeName(fileName);
    try {
      File? savedFile;
      String locationName = 'Downloads';
      String folderPath = '';

      if (kIsWeb) {
        await ExcelFile.download(safeName, Uint8List.fromList(fileBytes));
        if (context.mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✓ Downloaded: $safeName'),
              backgroundColor: AppColors.success,
            ),
          );
        }
        return;
      }

      if (Platform.isWindows) {
        final userProfile = Platform.environment['USERPROFILE'];
        Directory? winDownloads;
        if (userProfile != null) {
          final candidate = Directory('$userProfile\\Downloads');
          if (candidate.existsSync()) winDownloads = candidate;
        }
        winDownloads ??= await getDownloadsDirectory();
        if (winDownloads != null) {
          folderPath = winDownloads.path;
          savedFile = File('${winDownloads.path}/$safeName');
          await savedFile.writeAsBytes(fileBytes, flush: true);
          locationName = 'Downloads folder';
        }
      } else if (Platform.isAndroid) {
        bool savedDirectly = false;
        try {
          final downloadDir = Directory('/storage/emulated/0/Download');
          if (downloadDir.existsSync()) {
            folderPath = downloadDir.path;
            final target = File('${downloadDir.path}/$safeName');
            await target.writeAsBytes(fileBytes, flush: true);
            savedFile = target;
            savedDirectly = true;
            locationName = 'Downloads folder';
          }
        } catch (_) {}

        if (!savedDirectly) {
          final tempDir = await getTemporaryDirectory();
          folderPath = tempDir.path;
          final tempFile = File('${tempDir.path}/$safeName');
          await tempFile.writeAsBytes(fileBytes, flush: true);
          savedFile = tempFile;
          locationName = 'Downloads folder';
        }
      } else {
        final docsDir = await getApplicationDocumentsDirectory();
        folderPath = docsDir.path;
        savedFile = File('${docsDir.path}/$safeName');
        await savedFile.writeAsBytes(fileBytes, flush: true);
        locationName = 'Documents';
      }

      if (context.mounted) {
        Navigator.pop(context);
        if (savedFile != null) {
          await FileFolderHelper.askViewInFolder(
            context,
            fileName: safeName,
            locationName: locationName,
            filePath: savedFile.path,
            folderPath: folderPath,
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error saving file: $e'),
              backgroundColor: AppColors.error),
        );
      }
    }
  }

  Future<void> _printTable(BuildContext context) async {
    try {
      final doc = pw.Document();
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(24),
          build: (pw.Context ctx) => [
            pw.Text(title,
                style:
                    pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headers: headers,
              data: rows,
              headerStyle: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 9,
                  color: PdfColors.white),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColor.fromInt(0xFF1E1B4B)),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              cellAlignment: pw.Alignment.centerLeft,
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            ),
          ],
        ),
      );

      await Printing.layoutPdf(
        onLayout: (format) async => doc.save(),
        name: fileName.replaceAll('.xlsx', '.pdf'),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Print failed: $e'),
              backgroundColor: AppColors.error),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          // Header Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.table_chart_outlined,
                      color: Color(0xFF0284C7), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '$fileName • ${rows.length} ${rows.length == 1 ? 'record' : 'records'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          Expanded(child: ExcelPreviewTable(headers: headers, rows: rows)),

          const Divider(height: 1),

          if (_busy) const LinearProgressIndicator(minHeight: 2),
          // Action Buttons
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            vertical: 14, horizontal: 2),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        side: const BorderSide(color: AppColors.primary),
                      ),
                      icon: const Icon(Icons.download_rounded,
                          size: 18, color: AppColors.primary),
                      label: const Text(
                        'Download',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: AppColors.primary,
                        ),
                      ),
                      onPressed: _busy ? null : () => _run(_downloadFile),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            vertical: 14, horizontal: 2),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        side: const BorderSide(color: Color(0xFF0F172A)),
                      ),
                      icon: const Icon(Icons.print_outlined,
                          size: 18, color: Color(0xFF0F172A)),
                      label: const Text(
                        'Print',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      onPressed: _busy ? null : () => _run(_printTable),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            vertical: 14, horizontal: 2),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.share_outlined,
                          size: 18, color: Colors.white),
                      label: const Text(
                        'Share File',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      onPressed: _busy ? null : () => _run(_shareFile),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
