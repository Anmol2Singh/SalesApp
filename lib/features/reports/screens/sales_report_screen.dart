// lib/features/reports/screens/sales_report_screen.dart

import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/models/profile.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/export_preview_dialog.dart';
import '../../../core/widgets/pdf_preview_screen.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/sales_report_entry.dart';
import 'user_activity_report_screen.dart';

class SalesReportScreen extends ConsumerStatefulWidget {
  const SalesReportScreen({super.key});

  @override
  ConsumerState<SalesReportScreen> createState() => _SalesReportScreenState();
}

class _SalesReportScreenState extends ConsumerState<SalesReportScreen> {
  final _dtFmt = DateFormat('dd MMM yyyy, h:mm a');
  final _dFmt = DateFormat('dd MMM yyyy');
  final _currFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  String _search = '';

  String _cellValue(
    SalesReportEntry e,
    SalesReportColumn col,
    int index, {
    bool includeTime = false,
  }) {
    final fmt = includeTime ? _dtFmt : _dFmt;
    switch (col) {
      case SalesReportColumn.sno:
        return '${index + 1}';
      case SalesReportColumn.quoteNumber:
        return e.quoteNumber;
      case SalesReportColumn.sentAt:
        return fmt.format(e.sentAt.toLocal());
      case SalesReportColumn.customerName:
        return e.customerName;
      case SalesReportColumn.productName:
        return e.productName;
      case SalesReportColumn.salesPerson:
        return e.salesPersonName;
      case SalesReportColumn.totalAmount:
        return _currFmt.format(e.totalAmount);
      case SalesReportColumn.status:
        return e.status.toUpperCase();
      case SalesReportColumn.approvedBy:
        return e.approvedByName ?? '-';
      case SalesReportColumn.prospectLastComm:
        return e.prospectLastCommSummary ?? '-';
      case SalesReportColumn.prospectLastCommAt:
        return e.prospectLastCommAt != null
            ? fmt.format(e.prospectLastCommAt!.toLocal())
            : '-';
      case SalesReportColumn.leadLastComm:
        return e.leadLastCommSummary ?? '-';
      case SalesReportColumn.leadLastCommAt:
        return e.leadLastCommAt != null
            ? fmt.format(e.leadLastCommAt!.toLocal())
            : '-';
    }
  }

  String _headerLabel(SalesReportColumn col, {bool includeTime = false}) {
    if (!includeTime) {
      switch (col) {
        case SalesReportColumn.sentAt:
          return 'Sent Date';
        case SalesReportColumn.prospectLastCommAt:
          return 'Prospect Comm Date';
        case SalesReportColumn.leadLastCommAt:
          return 'Lead Comm Date';
        default:
          break;
      }
    }
    return col.label;
  }

  Future<({List<SalesReportColumn> columns, bool includeTime})?>
      _pickExportOptions(String format) async {
    final selected = <SalesReportColumn>{...SalesReportColumn.values};
    bool includeTime = false;
    return showDialog<({List<SalesReportColumn> columns, bool includeTime})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              Icon(
                format == 'Excel'
                    ? Icons.table_view_rounded
                    : Icons.picture_as_pdf_rounded,
                color: AppColors.primary,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Choose Columns for $format Export',
                  style: const TextStyle(
                      fontSize: 16.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            height: 430,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: includeTime,
                  title: const Text(
                    'Include time with dates',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Unchecked shows date only (e.g. 26 Dec 2026)',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  onChanged: (v) => setLocal(() => includeTime = v == true),
                ),
                const Divider(height: 1),
                Row(
                  children: [
                    Text(
                      '${selected.length} of ${SalesReportColumn.values.length} selected',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setLocal(
                          () => selected.addAll(SalesReportColumn.values)),
                      child: const Text('Select All'),
                    ),
                    TextButton(
                      onPressed: () => setLocal(selected.clear),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    children: [
                      for (final col in SalesReportColumn.values)
                        CheckboxListTile(
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: selected.contains(col),
                          title: Text(col.label,
                              style: const TextStyle(fontSize: 13.5)),
                          onChanged: (checked) {
                            setLocal(() {
                              if (checked == true) {
                                selected.add(col);
                              } else {
                                selected.remove(col);
                              }
                            });
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: selected.isEmpty
                  ? null
                  : () {
                      final ordered = SalesReportColumn.values
                          .where(selected.contains)
                          .toList();
                      Navigator.pop(
                        ctx,
                        (columns: ordered, includeTime: includeTime),
                      );
                    },
              icon: const Icon(LucideIcons.download, size: 16),
              label: Text('Continue to $format'),
            ),
          ],
        ),
      ),
    );
  }

  String _pdfSafe(String text) => text
      .replaceAll('₹', 'Rs. ')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll('·', '|')
      .replaceAll('→', '->');

  String _rangeLabel(SalesReportFilter f) {
    final (start, end) = f.resolveBounds();
    if (f.dateRange == SalesReportDateRange.today) {
      return _dFmt.format(start);
    }
    return '${_dFmt.format(start)} - ${_dFmt.format(end)}';
  }

  Future<void> _exportExcel(
    List<SalesReportEntry> rows,
    SalesReportFilter filter,
  ) async {
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No records to export.')),
      );
      return;
    }
    final opts = await _pickExportOptions('Excel');
    if (opts == null || opts.columns.isEmpty || !mounted) return;
    final cols = opts.columns;
    final includeTime = opts.includeTime;

    final exporter = ref.read(currentProfileProvider)?.fullName ?? 'Staff';
    final exportedAt = _dtFmt.format(DateTime.now());
    final totalVal = rows.fold<double>(0, (s, e) => s + e.totalAmount);
    final approvedCount = rows.where((e) => e.isApproved).length;
    final rangeStr = _rangeLabel(filter);

    final wb = xl.Excel.createExcel();
    const sheetName = 'Sales Report';
    final sheet = wb[sheetName];
    wb.setDefaultSheet(sheetName);
    if (wb.sheets.containsKey('Sheet1')) wb.delete('Sheet1');

    final colCount = cols.length;
    final lastCol = colCount - 1;

    final titleStyle = xl.CellStyle(
      bold: true,
      fontSize: 14,
      fontColorHex: xl.ExcelColor.white,
      backgroundColorHex: xl.ExcelColor.fromHexString('#1E1B4B'),
      horizontalAlign: xl.HorizontalAlign.Left,
      verticalAlign: xl.VerticalAlign.Center,
    );
    final subStyle = xl.CellStyle(
      italic: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.fromHexString('#E0E7FF'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#312E81'),
    );
    final metaStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.fromHexString('#1E293B'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#EEF2FF'),
    );
    final thinBorder = xl.Border(
      borderStyle: xl.BorderStyle.Thin,
      borderColorHex: xl.ExcelColor.fromHexString('#CBD5E1'),
    );
    final headerBorder = xl.Border(
      borderStyle: xl.BorderStyle.Thin,
      borderColorHex: xl.ExcelColor.fromHexString('#0F172A'),
    );
    final totalBorder = xl.Border(
      borderStyle: xl.BorderStyle.Medium,
      borderColorHex: xl.ExcelColor.fromHexString('#1E293B'),
    );
    final currencyFormat = xl.CustomNumericNumFormat(formatCode: '₹#,##0');

    final headerStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.white,
      backgroundColorHex: xl.ExcelColor.fromHexString('#193853'),
      horizontalAlign: xl.HorizontalAlign.Center,
      verticalAlign: xl.VerticalAlign.Center,
      topBorder: headerBorder,
      bottomBorder: headerBorder,
      leftBorder: headerBorder,
      rightBorder: headerBorder,
    );
    final evenStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.white,
      verticalAlign: xl.VerticalAlign.Center,
      topBorder: thinBorder,
      bottomBorder: thinBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final oddStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.fromHexString('#F1F5F9'),
      verticalAlign: xl.VerticalAlign.Center,
      topBorder: thinBorder,
      bottomBorder: thinBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final evenCurrencyStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.white,
      horizontalAlign: xl.HorizontalAlign.Right,
      verticalAlign: xl.VerticalAlign.Center,
      numberFormat: currencyFormat,
      topBorder: thinBorder,
      bottomBorder: thinBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final oddCurrencyStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.fromHexString('#F1F5F9'),
      horizontalAlign: xl.HorizontalAlign.Right,
      verticalAlign: xl.VerticalAlign.Center,
      numberFormat: currencyFormat,
      topBorder: thinBorder,
      bottomBorder: thinBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final totalStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.fromHexString('#0F172A'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#E2E8F0'),
      verticalAlign: xl.VerticalAlign.Center,
      topBorder: totalBorder,
      bottomBorder: totalBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final totalCurrencyStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.fromHexString('#0F172A'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#E2E8F0'),
      horizontalAlign: xl.HorizontalAlign.Right,
      verticalAlign: xl.VerticalAlign.Center,
      numberFormat: currencyFormat,
      topBorder: totalBorder,
      bottomBorder: totalBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );

    // Row 0: Title Banner
    sheet.appendRow(List.generate(
        colCount, (i) => xl.TextCellValue(i == 0 ? 'SALES REPORT - FINAL QUOTATIONS' : '')));
    if (lastCol > 0) {
      sheet.merge(
        xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
        xl.CellIndex.indexByColumnRow(columnIndex: lastCol, rowIndex: 0),
      );
    }
    for (int c = 0; c < colCount; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
          .cellStyle = titleStyle;
    }

    // Row 1: Audit Metadata (who exported & when)
    sheet.appendRow(List.generate(
      colCount,
      (i) => xl.TextCellValue(i == 0
          ? 'Role: ${filter.roleFilter.label}   |   Period: $rangeStr   |   Exported By: $exporter on $exportedAt'
          : ''),
    ));
    if (lastCol > 0) {
      sheet.merge(
        xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
        xl.CellIndex.indexByColumnRow(columnIndex: lastCol, rowIndex: 1),
      );
    }
    for (int c = 0; c < colCount; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 1))
          .cellStyle = subStyle;
    }

    // Row 2: KPI Summary Row
    sheet.appendRow(List.generate(
      colCount,
      (i) => xl.TextCellValue(i == 0
          ? 'Total Final Quotations: ${rows.length}   |   Approved: $approvedCount   |   Total Value: ${_currFmt.format(totalVal)}'
          : ''),
    ));
    if (lastCol > 0) {
      sheet.merge(
        xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 2),
        xl.CellIndex.indexByColumnRow(columnIndex: lastCol, rowIndex: 2),
      );
    }
    for (int c = 0; c < colCount; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 2))
          .cellStyle = metaStyle;
    }

    // Row 3: Blank spacer
    sheet.appendRow([xl.TextCellValue('')]);

    // Row 4: Table Headers
    final maxLens = List<int>.generate(
      colCount,
      (c) => _headerLabel(cols[c], includeTime: includeTime).length,
    );
    sheet.appendRow(cols
        .map((c) => xl.TextCellValue(_headerLabel(c, includeTime: includeTime)))
        .toList());
    for (int c = 0; c < colCount; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 4))
          .cellStyle = headerStyle;
    }

    // Data rows (all bordered + currency formatted numeric Quote Value)
    for (int i = 0; i < rows.length; i++) {
      final entry = rows[i];
      final rowIdx = 5 + i;
      sheet.appendRow(
        cols.indexed.map((pair) {
          final (cIdx, col) = pair;
          if (col == SalesReportColumn.sno) {
            final s = '${i + 1}';
            if (s.length > maxLens[cIdx]) maxLens[cIdx] = s.length;
            return xl.IntCellValue(i + 1);
          }
          if (col == SalesReportColumn.totalAmount) {
            final s = _currFmt.format(entry.totalAmount);
            if (s.length > maxLens[cIdx]) maxLens[cIdx] = s.length;
            return xl.DoubleCellValue(entry.totalAmount);
          }
          final text = _cellValue(entry, col, i, includeTime: includeTime);
          if (text.length > maxLens[cIdx]) maxLens[cIdx] = text.length;
          return xl.TextCellValue(text);
        }).toList(),
      );
      for (int c = 0; c < colCount; c++) {
        final isCurr = cols[c] == SalesReportColumn.totalAmount;
        sheet
            .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: rowIdx))
            .cellStyle = isCurr
                ? (i.isEven ? evenCurrencyStyle : oddCurrencyStyle)
                : (i.isEven ? evenStyle : oddStyle);
      }
    }

    // Total Row (live SUM formula formatted as currency + all borders)
    final totalRowIdx = 5 + rows.length;
    sheet.appendRow(cols.indexed.map((pair) {
      final (colIdx, col) = pair;
      if (col == SalesReportColumn.quoteNumber ||
          (col == cols.first && !cols.contains(SalesReportColumn.quoteNumber))) {
        final label = 'TOTAL (${rows.length})';
        if (label.length > maxLens[colIdx]) maxLens[colIdx] = label.length;
        return xl.TextCellValue(label);
      }
      if (col == SalesReportColumn.totalAmount) {
        final s = _currFmt.format(totalVal);
        if (s.length > maxLens[colIdx]) maxLens[colIdx] = s.length;
        final colLetter = String.fromCharCode(65 + colIdx);
        return xl.FormulaCellValue('SUM(${colLetter}6:$colLetter${5 + rows.length})');
      }
      return xl.TextCellValue('');
    }).toList());
    for (int c = 0; c < colCount; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: totalRowIdx))
          .cellStyle = cols[c] == SalesReportColumn.totalAmount
              ? totalCurrencyStyle
              : totalStyle;
    }

    // Auto-fit column widths to longest content with generous padding
    for (int c = 0; c < colCount; c++) {
      final fitWidth = (maxLens[c] + 5).clamp(9, 52).toDouble();
      sheet.setColumnWidth(c, fitWidth);
    }

    final bytes = Uint8List.fromList(wb.encode() ?? const []);
    final previewRows = <List<String>>[
      for (int i = 0; i < rows.length; i++)
        cols
            .map((c) => _cellValue(rows[i], c, i, includeTime: includeTime))
            .toList(),
    ];

    if (!mounted) return;
    await ExportPreviewDialog.show(
      context,
      title: 'Sales Report · Exported by $exporter ($exportedAt)',
      fileName:
          'Sales_Report_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx',
      headers: cols
          .map((c) => _headerLabel(c, includeTime: includeTime))
          .toList(),
      rows: previewRows,
      fileBytes: bytes,
    );
  }

  Future<void> _exportPdf(
    List<SalesReportEntry> rows,
    SalesReportFilter filter,
  ) async {
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No records to export.')),
      );
      return;
    }
    final opts = await _pickExportOptions('PDF');
    if (opts == null || opts.columns.isEmpty || !mounted) return;
    final cols = opts.columns;
    final includeTime = opts.includeTime;

    final exporter = ref.read(currentProfileProvider)?.fullName ?? 'Staff';
    final exportedAt = _dtFmt.format(DateTime.now());
    final totalVal = rows.fold<double>(0, (s, e) => s + e.totalAmount);
    final approvedCount = rows.where((e) => e.isApproved).length;
    final rangeStr = _rangeLabel(filter);

    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(20),
        header: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 10),
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const pw.BoxDecoration(
            color: PdfColor.fromInt(0xFF1E1B4B),
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'SALES REPORT - FINAL QUOTATIONS',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'Role: ${filter.roleFilter.label}  |  Period: $rangeStr  |  Total: ${rows.length}  |  Approved: $approvedCount  |  Value: Rs. ${totalVal.round()}',
                    style: const pw.TextStyle(
                      color: PdfColor.fromInt(0xFFE0E7FF),
                      fontSize: 8.5,
                    ),
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'Exported by: $exporter',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    exportedAt,
                    style: const pw.TextStyle(
                      color: PdfColor.fromInt(0xFFC7D2FE),
                      fontSize: 7.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        footer: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 6),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Exported by $exporter on $exportedAt',
                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
              ),
              pw.Text(
                'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
              ),
            ],
          ),
        ),
        build: (ctx) => [
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
            headerDecoration:
                const pw.BoxDecoration(color: PdfColor.fromInt(0xFF193853)),
            headerStyle: pw.TextStyle(
              fontSize: 6.4,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            cellStyle: const pw.TextStyle(fontSize: 6.2),
            oddRowDecoration:
                const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF1F5F9)),
            cellPadding:
                const pw.EdgeInsets.symmetric(horizontal: 3.5, vertical: 3.5),
            columnWidths: {
              for (int i = 0; i < cols.length; i++)
                i: pw.FlexColumnWidth(switch (cols[i]) {
                  SalesReportColumn.sno => 0.45,
                  SalesReportColumn.quoteNumber => 1.35,
                  SalesReportColumn.sentAt => 1.05,
                  SalesReportColumn.customerName => 1.5,
                  SalesReportColumn.productName => 1.75,
                  SalesReportColumn.salesPerson => 0.95,
                  SalesReportColumn.totalAmount => 0.95,
                  SalesReportColumn.status => 1.05,
                  SalesReportColumn.approvedBy => 1.15,
                  SalesReportColumn.prospectLastComm => 1.05,
                  SalesReportColumn.prospectLastCommAt => 1.0,
                  SalesReportColumn.leadLastComm => 1.55,
                  SalesReportColumn.leadLastCommAt => 1.0,
                }),
            },
            headers: cols
                .map((c) => _pdfSafe(_headerLabel(c, includeTime: includeTime)))
                .toList(),
            data: [
              for (int i = 0; i < rows.length; i++)
                cols
                    .map((c) => _pdfSafe(
                        _cellValue(rows[i], c, i, includeTime: includeTime)))
                    .toList(),
            ],
          ),
        ],
      ),
    );

    final bytes = await doc.save();
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(
          pdfBytes: bytes,
          fileName:
              'Sales_Report_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.pdf',
        ),
      ),
    );
  }

  Future<void> _pickCustomRange(SalesReportFilter filter) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: now.add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(
        start: filter.customStart ?? DateTime(now.year, now.month, 1),
        end: filter.customEnd ?? now,
      ),
    );
    if (picked != null) {
      ref.read(salesReportFilterProvider.notifier).state = filter.copyWith(
        dateRange: SalesReportDateRange.custom,
        customStart: picked.start,
        customEnd: picked.end,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentProfile = ref.watch(currentProfileProvider);
    final canViewAll = isSalesReportPrivileged(currentProfile);
    final filter = ref.watch(salesReportFilterProvider);
    final entriesAsync = ref.watch(salesReportEntriesProvider);
    final usersAsync = canViewAll ? ref.watch(allUsersProvider) : null;
    final allUsers = usersAsync?.asData?.value ?? const <Profile>[];
    final roleUsers = canViewAll
        ? allUsers.where((p) => filter.roleFilter.matchesProfile(p)).toList()
        : const <Profile>[];

    final allEntries = entriesAsync.asData?.value ?? const <SalesReportEntry>[];
    final q = _search.trim().toLowerCase();
    final filteredEntries = q.isEmpty
        ? allEntries
        : allEntries.where((e) {
            return '${e.quoteNumber} ${e.customerName} ${e.productName} ${e.salesPersonName} ${e.approvedByName ?? ''}'
                .toLowerCase()
                .contains(q);
          }).toList();

    final totalValue =
        filteredEntries.fold<double>(0, (s, e) => s + e.totalAmount);
    final approvedCount = filteredEntries.where((e) => e.isApproved).length;
    final uniquePeople = filteredEntries
        .map((e) => e.salesPersonId ?? e.salesPersonName)
        .toSet()
        .length;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // Gradient Hero Header matching Daily Tasks style
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1E1B4B), Color(0xFF312E81), Color(0xFF3730A3)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    if (MediaQuery.sizeOf(context).width < 900)
                      IconButton(
                        tooltip: 'Back',
                        color: Colors.white,
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () {
                          if (context.canPop()) {
                            context.pop();
                          } else {
                            context.go(AppRoutes.adminDashboard);
                          }
                        },
                      ),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(LucideIcons.trendingUp,
                          color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Sales Report',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            '${filteredEntries.length} final quotation${filteredEntries.length == 1 ? '' : 's'} · ${_rangeLabel(filter)}',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Export PDF',
                      color: Colors.white,
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 22),
                      onPressed: () => _exportPdf(filteredEntries, filter),
                    ),
                    IconButton(
                      tooltip: 'Export Excel',
                      color: Colors.white,
                      icon: const Icon(Icons.table_view_rounded, size: 22),
                      onPressed: () => _exportExcel(filteredEntries, filter),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      color: Colors.white,
                      icon: const Icon(LucideIcons.refreshCw, size: 19),
                      onPressed: () => ref.invalidate(salesReportEntriesProvider),
                    ),
                  ],
                ),
              ),
            ),
          ),

          Expanded(
            child: RefreshIndicator(
              onRefresh: () async =>
                  ref.refresh(salesReportEntriesProvider.future),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
                children: [
                  // KPI Summary Row (compact 2x2 on mobile with zero dead gap)
                  LayoutBuilder(builder: (context, c) {
                    final wide = c.maxWidth >= 680;
                    final cards = [
                      _SalesKpi(
                        icon: LucideIcons.fileCheck2,
                        label: 'Final Quotations',
                        value: '${filteredEntries.length}',
                        color: AppColors.primary,
                      ),
                      _SalesKpi(
                        icon: LucideIcons.badgeCheck,
                        label: 'Approved',
                        value: '$approvedCount',
                        color: AppColors.success,
                      ),
                      _SalesKpi(
                        icon: LucideIcons.indianRupee,
                        label: 'Total Value',
                        value: _currFmt.format(totalValue),
                        color: const Color(0xFF2563EB),
                      ),
                      _SalesKpi(
                        icon: LucideIcons.users,
                        label: 'Sales People',
                        value: '$uniquePeople',
                        color: const Color(0xFFD97706),
                      ),
                    ];
                    if (wide) {
                      return Row(
                        children: [
                          for (int i = 0; i < cards.length; i++) ...[
                            if (i > 0) const SizedBox(width: 10),
                            Expanded(child: cards[i]),
                          ],
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: cards[0]),
                            const SizedBox(width: 10),
                            Expanded(child: cards[1]),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(child: cards[2]),
                            const SizedBox(width: 10),
                            Expanded(child: cards[3]),
                          ],
                        ),
                      ],
                    );
                  }),
                  const SizedBox(height: 14),

                  // Role Filters (shown only to admins / managers)
                  if (canViewAll) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final role in SalesReportRoleFilter.values) ...[
                            ChoiceChip(
                              label: Text(role.label),
                              selected: filter.roleFilter == role,
                              selectedColor: const Color(0xFF1E1B4B),
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: filter.roleFilter == role
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                              checkmarkColor: Colors.white,
                              onSelected: (_) {
                                ref
                                    .read(salesReportFilterProvider.notifier)
                                    .state = filter.copyWith(
                                  roleFilter: role,
                                  clearSelectedUser: true,
                                );
                              },
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Date Filters (compact horizontal strip on mobile)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final dr in SalesReportDateRange.values) ...[
                          ChoiceChip(
                            label: Text(dr == SalesReportDateRange.custom &&
                                    filter.dateRange ==
                                        SalesReportDateRange.custom
                                ? _rangeLabel(filter)
                                : dr.label),
                            selected: filter.dateRange == dr,
                            selectedColor: AppColors.primary,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: filter.dateRange == dr
                                  ? Colors.white
                                  : AppColors.textPrimary,
                            ),
                            checkmarkColor: Colors.white,
                            onSelected: (_) {
                              if (dr == SalesReportDateRange.custom) {
                                _pickCustomRange(filter);
                              } else {
                                ref
                                    .read(salesReportFilterProvider.notifier)
                                    .state = filter.copyWith(dateRange: dr);
                              }
                            },
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Person dropdown (admins / managers only) + Search bar
                  LayoutBuilder(builder: (context, c) {
                    final wide = c.maxWidth >= 680;
                    final personDropdown = (!canViewAll || roleUsers.isEmpty)
                        ? null
                        : DropdownButtonFormField<String?>(
                            initialValue: roleUsers
                                    .any((u) => u.id == filter.selectedUserId)
                                ? filter.selectedUserId
                                : null,
                            isExpanded: true,
                            isDense: true,
                            decoration: InputDecoration(
                              labelText: 'Person',
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            items: [
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text(
                                  filter.roleFilter == SalesReportRoleFilter.all
                                      ? 'All Staff'
                                      : 'All ${filter.roleFilter.label}',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              ...roleUsers.map((u) => DropdownMenuItem<String?>(
                                    value: u.id,
                                    child: Text(
                                      u.fullName,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  )),
                            ],
                            onChanged: (v) {
                              ref
                                  .read(salesReportFilterProvider.notifier)
                                  .state = filter.copyWith(
                                selectedUserId: v,
                                clearSelectedUser: v == null,
                              );
                            },
                          );

                    final searchField = TextField(
                      decoration: InputDecoration(
                        hintText:
                            'Search quote #, customer, product, sales person...',
                        prefixIcon: const Icon(LucideIcons.search, size: 18),
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              const BorderSide(color: AppColors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              const BorderSide(color: AppColors.border),
                        ),
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    );

                    if (wide && personDropdown != null) {
                      return Row(
                        children: [
                          SizedBox(width: 220, child: personDropdown),
                          const SizedBox(width: 10),
                          Expanded(child: searchField),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (personDropdown != null) ...[
                          personDropdown,
                          const SizedBox(height: 10),
                        ],
                        searchField,
                      ],
                    );
                  }),
                  const SizedBox(height: 14),

                  // Entries List
                  entriesAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (e, _) => Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text('Error loading sales report: $e'),
                    ),
                    data: (_) {
                      if (filteredEntries.isEmpty) {
                        return Container(
                          padding: const EdgeInsets.all(40),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: const Column(
                            children: [
                              Icon(LucideIcons.fileSearch,
                                  size: 40, color: AppColors.textSecondary),
                              SizedBox(height: 12),
                              Text(
                                'No Final Quotations Found',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Try adjusting the role, person, or date range filter.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return Column(
                        children: [
                          for (final entry in filteredEntries)
                            _SalesReportEntryCard(
                              entry: entry,
                              dtFmt: _dtFmt,
                              currFmt: _currFmt,
                            ),
                        ],
                      );
                    },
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

class _SalesKpi extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _SalesKpi({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SalesReportEntryCard extends StatelessWidget {
  final SalesReportEntry entry;
  final DateFormat dtFmt;
  final NumberFormat currFmt;

  const _SalesReportEntryCard({
    required this.entry,
    required this.dtFmt,
    required this.currFmt,
  });

  @override
  Widget build(BuildContext context) {
    final approved = entry.isApproved;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: Quote # + Status + Value
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  entry.quoteNumber,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: approved
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  entry.status.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: approved
                        ? const Color(0xFF15803D)
                        : const Color(0xFFB45309),
                  ),
                ),
              ),
              const Spacer(),
              Text(
                currFmt.format(entry.totalAmount),
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Customer & Product
          Text(
            entry.customerName,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _IconMeta(LucideIcons.package, entry.productName),
              _IconMeta(LucideIcons.user, 'Sales: ${entry.salesPersonName}'),
              _IconMeta(
                LucideIcons.badgeCheck,
                'Approved: ${entry.approvedByName ?? 'Pending'}',
              ),
              _IconMeta(
                LucideIcons.clock3,
                dtFmt.format(entry.sentAt.toLocal()),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 8),

          // Prospect & Lead Last Communication
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _CommBadge(
                label: 'Prospect Last Comm',
                text: entry.prospectLastCommSummary,
                at: entry.prospectLastCommAt,
                dtFmt: dtFmt,
                color: const Color(0xFF2563EB),
              ),
              _CommBadge(
                label: 'Lead Last Comm',
                text: entry.leadLastCommSummary,
                at: entry.leadLastCommAt,
                dtFmt: dtFmt,
                color: const Color(0xFF7C3AED),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IconMeta extends StatelessWidget {
  final IconData icon;
  final String text;
  const _IconMeta(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: AppColors.textSecondary),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _CommBadge extends StatelessWidget {
  final String label;
  final String? text;
  final DateTime? at;
  final DateFormat dtFmt;
  final Color color;

  const _CommBadge({
    required this.label,
    required this.text,
    required this.at,
    required this.dtFmt,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final hasData = at != null || (text != null && text!.isNotEmpty);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            hasData
                ? '${text ?? 'Updated'}${at != null ? ' · ${dtFmt.format(at!.toLocal())}' : ''}'
                : 'No communication recorded',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
