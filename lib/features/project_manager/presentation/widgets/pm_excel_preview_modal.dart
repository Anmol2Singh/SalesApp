import '../../../../core/services/excel_report.dart';
import '../../../../core/services/excel_file.dart';
import '../../../../core/widgets/excel_preview_table.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/services/pm_directory_export.dart';
import '../../data/services/pm_excel_service.dart';
import 'pm_pdf_columns_config_dialog.dart';

class PmExcelPreviewModal extends StatefulWidget {
  final List<dynamic> records;
  final bool isPurchase;
  final String companyName;
  final bool filtered;

  const PmExcelPreviewModal({
    super.key,
    required this.records,
    required this.isPurchase,
    required this.companyName,
    this.filtered = false,
  });

  @override
  State<PmExcelPreviewModal> createState() => _PmExcelPreviewModalState();
}

class _PmExcelPreviewModalState extends State<PmExcelPreviewModal> {
  static const _green = Color(0xFF047857);
  ReportSheet? _report;
  List<List<String>> _rows = [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadColumns();
  }

  Future<void> _loadColumns() async {
    final settings = await PmExportFormat.excel.loadColumns();
    if (!mounted) return;
    final report = PmExcelService.directory(
      records: widget.records,
      companyName: widget.companyName,
      isPurchase: widget.isPurchase,
      columns: PmDirectoryColumn.selected(settings),
    );
    setState(() {
      _report = report;
      _rows = report.preview;
      _error = null;
    });
  }

  Future<void> _configure() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => PmPdfColumnsConfigDialog(
        format: PmExportFormat.excel,
        showConfirmation: false,
        isPurchase: widget.isPurchase,
      ),
    );
    if (mounted && saved == true) await _loadColumns();
  }

  Future<void> _export({bool share = false}) async {
    if (_busy || _report == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final company =
          widget.companyName.replaceAll(RegExp(r'[\s/\\?%*:|"<>]+'), '_');
      final type = widget.isPurchase ? 'Vendor' : 'Project';
      final suffix = widget.filtered ? '_Filtered' : '';
      final filename = '${company}_${type}_Directory$suffix.xlsx';
      final bytes = _report!.encode();
      if (share) {
        await ExcelFile.share(context, filename, bytes);
      } else {
        await ExcelFile.download(filename, bytes);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not export Excel. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final ready = !_busy && _report != null && widget.records.isNotEmpty;
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: EdgeInsets.all(compact ? 10 : 24),
      child: Container(
        width: 1120,
        height: 760,
        padding: EdgeInsets.all(compact ? 12 : 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.fileSpreadsheet,
                    size: 21, color: _green),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Excel Export Preview',
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A))),
                ),
                IconButton(
                  tooltip: 'Share Excel',
                  onPressed: ready ? () => _export(share: true) : null,
                  icon: const Icon(LucideIcons.share2, size: 18),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(LucideIcons.x, size: 18),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            Text(
              '${widget.companyName}  ·  ${widget.records.length} ${widget.isPurchase ? "vendors" : "projects"}  ·  ${_report?.headers.length ?? 0} columns',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _report == null
                  ? const Center(child: CircularProgressIndicator())
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: ExcelPreviewTable(
                          headers: _report!.headers,
                          rows: _rows,
                          numeric: _report!.moneyColumns),
                    ),
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy || _report == null ? null : _configure,
                  icon: const Icon(LucideIcons.slidersHorizontal, size: 16),
                  label: Text(compact ? 'Columns' : 'Excel Export Columns'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _green),
                  onPressed: ready ? () => _export() : null,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(LucideIcons.download, size: 16),
                  label: Text(compact ? 'Download' : 'Download Excel (.xlsx)'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
