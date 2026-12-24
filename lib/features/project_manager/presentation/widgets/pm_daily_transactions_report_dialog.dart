// lib/features/project_manager/presentation/widgets/pm_daily_transactions_report_dialog.dart

import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../core/widgets/pdf_preview_screen.dart';
import '../../data/models/pm_daily_transaction.dart';
import '../../providers/pm_company_provider.dart';
import '../../providers/pm_providers.dart';
import '../theme/pm_tokens.dart';

class PmDailyTransactionsReportDialog extends ConsumerStatefulWidget {
  const PmDailyTransactionsReportDialog({super.key});

  @override
  ConsumerState<PmDailyTransactionsReportDialog> createState() =>
      _PmDailyTransactionsReportDialogState();
}

class _PmDailyTransactionsReportDialogState
    extends ConsumerState<PmDailyTransactionsReportDialog> {
  final _searchCtrl = TextEditingController();
  final _currencyFmt =
      NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  final _dateFmt = DateFormat('dd MMM yyyy');
  final _pdfDateFmt = DateFormat('dd/MM/yyyy');

  String _timeframe = 'Month'; // Today, Week, Month, Year, Lifetime, Custom
  DateTime? _startDate;
  DateTime? _endDate;
  String _entryNature = 'ALL'; // ALL, Sale, Purchase, Expense
  String _flowType = 'ALL'; // ALL, Credit, Debit
  String _paymentMode = 'ALL';
  String _firmName = 'ALL';
  String _partyName = 'ALL';
  String _purpose = 'ALL';
  String _searchQuery = '';

  bool _isLoading = true;
  bool _isExporting = false;
  String? _error;
  List<PmDailyTransaction> _allTransactions = [];

  @override
  void initState() {
    super.initState();
    final filter = ref.read(dailyTransactionsFilterProvider);
    _timeframe = filter.timeframe;
    _startDate = filter.startDate;
    _endDate = filter.endDate;
    _entryNature = filter.entryNature;
    _flowType = filter.flowType;
    _paymentMode = filter.paymentMode;
    _firmName = filter.firmName;
    _partyName = filter.partyName;
    _purpose = filter.transactionName;
    _loadData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final repo = ref.read(pmDailyTransactionsRepositoryProvider);
      final activeCompany = ref.read(pmActiveCompanyProvider);
      final list = await repo.getDailyTransactions(
        companyId: activeCompany.id,
        startDate: null,
        endDate: null,
        firmName: 'ALL',
        partyName: 'ALL',
        paymentMode: 'ALL',
        transactionName: 'ALL',
        entryNature: 'ALL',
        flowType: 'ALL',
      );
      if (mounted) {
        setState(() {
          _allTransactions = list;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  (DateTime?, DateTime?) _effectiveDateRange() {
    final now = DateTime.now();
    switch (_timeframe) {
      case 'Today':
        return (
          DateTime(now.year, now.month, now.day),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case 'Week':
        final start = now.subtract(Duration(days: now.weekday - 1));
        return (
          DateTime(start.year, start.month, start.day),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case 'Month':
        return (
          DateTime(now.year, now.month, 1),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case 'Year':
        return (
          DateTime(now.year, 1, 1),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case 'Custom':
        return (
          _startDate != null
              ? DateTime(_startDate!.year, _startDate!.month, _startDate!.day)
              : null,
          _endDate != null
              ? DateTime(
                  _endDate!.year, _endDate!.month, _endDate!.day, 23, 59, 59)
              : null,
        );
      default:
        return (null, null);
    }
  }

  List<PmDailyTransaction> get _filtered {
    final (start, end) = _effectiveDateRange();
    final q = _searchQuery.trim().toLowerCase();

    return _allTransactions.where((t) {
      if (start != null && t.date.isBefore(start)) return false;
      if (end != null && t.date.isAfter(end)) return false;
      if (_entryNature != 'ALL' &&
          t.entryNature.displayName.toLowerCase() != _entryNature.toLowerCase()) {
        return false;
      }
      if (_flowType != 'ALL' &&
          t.type.name.toLowerCase() != _flowType.toLowerCase()) {
        return false;
      }
      if (_paymentMode != 'ALL' && t.paymentMode != _paymentMode) return false;
      if (_firmName != 'ALL' && t.firmName != _firmName) return false;
      if (_partyName != 'ALL' && t.partyName != _partyName) return false;
      if (_purpose != 'ALL' && t.transactionName != _purpose) return false;
      if (q.isNotEmpty) {
        final match = t.partyName.toLowerCase().contains(q) ||
            t.firmName.toLowerCase().contains(q) ||
            t.transactionName.toLowerCase().contains(q) ||
            t.paymentMode.toLowerCase().contains(q) ||
            t.entryNature.displayName.toLowerCase().contains(q) ||
            (t.remark?.toLowerCase().contains(q) ?? false);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  List<String> _uniqueValues(String Function(PmDailyTransaction t) selector) {
    final set = <String>{};
    for (final t in _allTransactions) {
      final v = selector(t).trim();
      if (v.isNotEmpty) set.add(v);
    }
    final list = set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : DateTimeRange(
              start: DateTime(now.year, now.month, 1),
              end: now,
            ),
    );
    if (picked != null) {
      setState(() {
        _timeframe = 'Custom';
        _startDate = picked.start;
        _endDate = picked.end;
      });
    }
  }

  void _resetFilters() {
    _searchCtrl.clear();
    setState(() {
      _timeframe = 'Lifetime';
      _startDate = null;
      _endDate = null;
      _entryNature = 'ALL';
      _flowType = 'ALL';
      _paymentMode = 'ALL';
      _firmName = 'ALL';
      _partyName = 'ALL';
      _purpose = 'ALL';
      _searchQuery = '';
    });
  }

  String _rangeLabel() {
    final (start, end) = _effectiveDateRange();
    if (start == null && end == null) return 'All Time (Lifetime)';
    if (start != null && end != null) {
      return '${_dateFmt.format(start)} - ${_dateFmt.format(end)}';
    }
    if (start != null) return 'From ${_dateFmt.format(start)}';
    return 'Up to ${_dateFmt.format(end!)}';
  }

  Future<void> _exportPdf(List<PmDailyTransaction> rows) async {
    if (rows.isEmpty) return;
    setState(() => _isExporting = true);
    try {
      final activeCompany = ref.read(pmActiveCompanyProvider);
      final doc = pw.Document();
      final pdfNum = NumberFormat('#,##,##0.00', 'en_IN');

      double totalIn = 0;
      double totalOut = 0;
      for (final r in rows) {
        totalIn += r.creditAmount;
        totalOut += r.debitAmount;
      }
      final net = totalIn - totalOut;

      final filterSummary = <String>[
        'Period: ${_rangeLabel()}',
        if (_entryNature != 'ALL') 'Type: $_entryNature',
        if (_flowType != 'ALL') 'Flow: $_flowType',
        if (_paymentMode != 'ALL') 'Mode: $_paymentMode',
        if (_firmName != 'ALL') 'Firm: $_firmName',
        if (_partyName != 'ALL') 'Party: $_partyName',
        if (_purpose != 'ALL') 'Purpose: $_purpose',
        if (_searchQuery.trim().isNotEmpty) 'Search: "${_searchQuery.trim()}"',
      ].join('  |  ');

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(24),
          header: (ctx) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Daily Transactions Report',
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.indigo900,
                    ),
                  ),
                  pw.Text(
                    activeCompany.name,
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                filterSummary,
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
              ),
              pw.SizedBox(height: 8),
              pw.Divider(color: PdfColors.grey300, thickness: 0.8),
            ],
          ),
          build: (ctx) => [
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                children: [
                  pw.Text('Inflow: Rs. ${pdfNum.format(totalIn)}',
                      style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.green800)),
                  pw.Text('Outflow: Rs. ${pdfNum.format(totalOut)}',
                      style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.red800)),
                  pw.Text('Net Balance: Rs. ${pdfNum.format(net)}',
                      style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                          color: net >= 0 ? PdfColors.green900 : PdfColors.red900)),
                  pw.Text('Entries: ${rows.length}',
                      style: pw.TextStyle(
                          fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.indigo900),
              cellStyle: const pw.TextStyle(fontSize: 7.8),
              cellAlignment: pw.Alignment.centerLeft,
              columnWidths: {
                0: const pw.FixedColumnWidth(26),
                1: const pw.FixedColumnWidth(58),
                2: const pw.FlexColumnWidth(2),
                3: const pw.FixedColumnWidth(55),
                4: const pw.FlexColumnWidth(1.6),
                5: const pw.FixedColumnWidth(65),
                6: const pw.FlexColumnWidth(1.5),
                7: const pw.FixedColumnWidth(68),
                8: const pw.FixedColumnWidth(68),
                9: const pw.FlexColumnWidth(1.8),
              },
              headers: [
                '#',
                'Date',
                'Party',
                'Type',
                'Purpose',
                'Mode',
                'Firm',
                'Inflow',
                'Outflow',
                'Remark',
              ],
              data: [
                for (int i = 0; i < rows.length; i++)
                  [
                    '${i + 1}',
                    _pdfDateFmt.format(rows[i].date),
                    rows[i].partyName,
                    rows[i].entryNature.displayName,
                    rows[i].transactionName,
                    rows[i].paymentMode,
                    rows[i].firmName,
                    rows[i].creditAmount > 0
                        ? pdfNum.format(rows[i].creditAmount)
                        : '-',
                    rows[i].debitAmount > 0
                        ? pdfNum.format(rows[i].debitAmount)
                        : '-',
                    rows[i].remark ?? '',
                  ],
              ],
            ),
          ],
          footer: (ctx) => pw.Container(
            alignment: pw.Alignment.centerRight,
            margin: const pw.EdgeInsets.only(top: 8),
            child: pw.Text(
              'Generated on ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}  |  Page ${ctx.pageNumber} of ${ctx.pagesCount}',
              style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
            ),
          ),
        ),
      );

      final Uint8List bytes = await doc.save();
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PdfPreviewScreen(
            pdfBytes: bytes,
            fileName:
                'Daily_Transactions_Report_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.pdf',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF export failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportExcel(List<PmDailyTransaction> rows) async {
    if (rows.isEmpty) return;
    setState(() => _isExporting = true);
    try {
      final workbook = xl.Excel.createExcel();
      final sheet = workbook['Daily Transactions'];
      workbook.setDefaultSheet('Daily Transactions');
      if (workbook.sheets.containsKey('Sheet1')) {
        workbook.delete('Sheet1');
      }

      sheet.appendRow([
        xl.TextCellValue('#'),
        xl.TextCellValue('Date'),
        xl.TextCellValue('Party'),
        xl.TextCellValue('Type'),
        xl.TextCellValue('Flow'),
        xl.TextCellValue('Purpose'),
        xl.TextCellValue('Payment Mode'),
        xl.TextCellValue('Firm'),
        xl.TextCellValue('Inflow (Credit)'),
        xl.TextCellValue('Outflow (Debit)'),
        xl.TextCellValue('Remark'),
      ]);

      double totalIn = 0;
      double totalOut = 0;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        totalIn += r.creditAmount;
        totalOut += r.debitAmount;
        sheet.appendRow([
          xl.IntCellValue(i + 1),
          xl.TextCellValue(_pdfDateFmt.format(r.date)),
          xl.TextCellValue(r.partyName),
          xl.TextCellValue(r.entryNature.displayName),
          xl.TextCellValue(r.type.displayName),
          xl.TextCellValue(r.transactionName),
          xl.TextCellValue(r.paymentMode),
          xl.TextCellValue(r.firmName),
          xl.DoubleCellValue(r.creditAmount),
          xl.DoubleCellValue(r.debitAmount),
          xl.TextCellValue(r.remark ?? ''),
        ]);
      }

      sheet.appendRow([
        xl.TextCellValue(''),
        xl.TextCellValue(''),
        xl.TextCellValue('TOTALS'),
        xl.TextCellValue(''),
        xl.TextCellValue(''),
        xl.TextCellValue(''),
        xl.TextCellValue(''),
        xl.TextCellValue(''),
        xl.DoubleCellValue(totalIn),
        xl.DoubleCellValue(totalOut),
        xl.TextCellValue('Net: ${totalIn - totalOut}'),
      ]);

      final encoded = workbook.encode();
      if (encoded != null) {
        final filename =
            'Daily_Transactions_Report_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';
        await Printing.sharePdf(
          bytes: Uint8List.fromList(encoded),
          filename: filename,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Excel export failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final rows = _filtered;

    double totalIn = 0;
    double totalOut = 0;
    for (final r in rows) {
      totalIn += r.creditAmount;
      totalOut += r.debitAmount;
    }
    final net = totalIn - totalOut;

    final modes = _uniqueValues((t) => t.paymentMode);
    final firms = _uniqueValues((t) => t.firmName);
    final parties = _uniqueValues((t) => t.partyName);
    final purposes = _uniqueValues((t) => t.transactionName);

    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 10 : 24,
        vertical: isMobile ? 16 : 24,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 960,
          maxHeight: isMobile
              ? MediaQuery.of(context).size.height * 0.92
              : 740,
        ),
        child: Padding(
          padding: EdgeInsets.all(isMobile ? 14 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(isMobile ? 7 : 9),
                    decoration: BoxDecoration(
                      color: pm.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(LucideIcons.fileSpreadsheet,
                        color: pm.primary, size: isMobile ? 18 : 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isMobile ? 'Daily Report' : 'Daily Transactions Report',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: isMobile ? 15.5 : 17,
                            fontWeight: FontWeight.w700,
                            color: pm.foreground,
                          ),
                        ),
                        Text(
                          _rangeLabel(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5, color: pm.mutedForeground),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _resetFilters,
                    tooltip: 'Reset filters',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(LucideIcons.rotateCcw, size: 17),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Timeframe chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    'Today',
                    'Week',
                    'Month',
                    'Year',
                    'Lifetime',
                    'Custom'
                  ].map((tf) {
                    final selected = _timeframe == tf;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(tf, style: const TextStyle(fontSize: 12)),
                        selected: selected,
                        selectedColor: pm.primary,
                        labelStyle: TextStyle(
                          color: selected
                              ? pm.primaryForeground
                              : pm.mutedForeground,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.normal,
                        ),
                        onSelected: (v) {
                          if (!v) return;
                          if (tf == 'Custom') {
                            _pickCustomRange();
                          } else {
                            setState(() {
                              _timeframe = tf;
                              _startDate = null;
                              _endDate = null;
                            });
                          }
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 10),

              // All Dropdown Filters + Search (2-column grid on mobile!)
              if (isMobile) ...[
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: 'Search keyword...',
                    prefixIcon: const Icon(LucideIcons.search, size: 15),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: pm.border),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildFilterDropdown(
                        label: 'Type',
                        value: _entryNature,
                        items: const ['ALL', 'Sale', 'Purchase', 'Expense'],
                        onChanged: (v) => setState(() => _entryNature = v),
                        pm: pm,
                        width: double.infinity,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildFilterDropdown(
                        label: 'Flow',
                        value: _flowType,
                        items: const ['ALL', 'Credit', 'Debit'],
                        onChanged: (v) => setState(() => _flowType = v),
                        pm: pm,
                        width: double.infinity,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildFilterDropdown(
                        label: 'Mode',
                        value:
                            modes.contains(_paymentMode) ? _paymentMode : 'ALL',
                        items: ['ALL', ...modes],
                        onChanged: (v) => setState(() => _paymentMode = v),
                        pm: pm,
                        width: double.infinity,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildFilterDropdown(
                        label: 'Firm',
                        value: firms.contains(_firmName) ? _firmName : 'ALL',
                        items: ['ALL', ...firms],
                        onChanged: (v) => setState(() => _firmName = v),
                        pm: pm,
                        width: double.infinity,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildFilterDropdown(
                        label: 'Party / Emp',
                        value:
                            parties.contains(_partyName) ? _partyName : 'ALL',
                        items: ['ALL', ...parties],
                        onChanged: (v) => setState(() => _partyName = v),
                        pm: pm,
                        width: double.infinity,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildFilterDropdown(
                        label: 'Purpose',
                        value:
                            purposes.contains(_purpose) ? _purpose : 'ALL',
                        items: ['ALL', ...purposes],
                        onChanged: (v) => setState(() => _purpose = v),
                        pm: pm,
                        width: double.infinity,
                      ),
                    ),
                  ],
                ),
              ] else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: 210,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        style: const TextStyle(fontSize: 12.5),
                        decoration: InputDecoration(
                          hintText: 'Search keyword...',
                          prefixIcon: const Icon(LucideIcons.search, size: 15),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: pm.border),
                          ),
                        ),
                      ),
                    ),
                    _buildFilterDropdown(
                      label: 'Type',
                      value: _entryNature,
                      items: const ['ALL', 'Sale', 'Purchase', 'Expense'],
                      onChanged: (v) => setState(() => _entryNature = v),
                      pm: pm,
                    ),
                    _buildFilterDropdown(
                      label: 'Flow',
                      value: _flowType,
                      items: const ['ALL', 'Credit', 'Debit'],
                      onChanged: (v) => setState(() => _flowType = v),
                      pm: pm,
                    ),
                    _buildFilterDropdown(
                      label: 'Mode',
                      value: modes.contains(_paymentMode) ? _paymentMode : 'ALL',
                      items: ['ALL', ...modes],
                      onChanged: (v) => setState(() => _paymentMode = v),
                      pm: pm,
                    ),
                    _buildFilterDropdown(
                      label: 'Firm',
                      value: firms.contains(_firmName) ? _firmName : 'ALL',
                      items: ['ALL', ...firms],
                      onChanged: (v) => setState(() => _firmName = v),
                      pm: pm,
                    ),
                    _buildFilterDropdown(
                      label: 'Party / Emp',
                      value: parties.contains(_partyName) ? _partyName : 'ALL',
                      items: ['ALL', ...parties],
                      onChanged: (v) => setState(() => _partyName = v),
                      pm: pm,
                      width: 170,
                    ),
                    _buildFilterDropdown(
                      label: 'Purpose',
                      value: purposes.contains(_purpose) ? _purpose : 'ALL',
                      items: ['ALL', ...purposes],
                      onChanged: (v) => setState(() => _purpose = v),
                      pm: pm,
                      width: 160,
                    ),
                  ],
                ),
              const SizedBox(height: 14),

              // Summary Strip
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: pm.muted.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pm.border),
                ),
                child: Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    _MiniKpi(
                        label: 'Inflow',
                        value: _currencyFmt.format(totalIn),
                        color: pm.success),
                    _MiniKpi(
                        label: 'Outflow',
                        value: _currencyFmt.format(totalOut),
                        color: pm.destructive),
                    _MiniKpi(
                        label: 'Net Balance',
                        value: _currencyFmt.format(net),
                        color: net >= 0 ? pm.success : pm.destructive),
                    _MiniKpi(
                        label: 'Entries',
                        value: '${rows.length}',
                        color: pm.primary),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Preview List
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(
                            child: Text('Failed to load report: $_error',
                                style: TextStyle(color: pm.destructive)))
                        : rows.isEmpty
                            ? Center(
                                child: Text(
                                  'No transactions match the selected filters.',
                                  style: TextStyle(
                                      color: pm.mutedForeground, fontSize: 13),
                                ),
                              )
                            : ListView.separated(
                                itemCount: rows.length,
                                separatorBuilder: (_, __) =>
                                    Divider(height: 1, color: pm.border),
                                itemBuilder: (_, i) {
                                  final tx = rows[i];
                                  final isCredit = tx.creditAmount > 0;
                                  final amt = isCredit
                                      ? tx.creditAmount
                                      : tx.debitAmount;
                                  return ListTile(
                                    dense: true,
                                    leading: CircleAvatar(
                                      radius: 15,
                                      backgroundColor: (isCredit
                                              ? pm.success
                                              : pm.destructive)
                                          .withValues(alpha: 0.12),
                                      child: Icon(
                                        isCredit
                                            ? LucideIcons.arrowDownLeft
                                            : LucideIcons.arrowUpRight,
                                        size: 15,
                                        color: isCredit
                                            ? pm.success
                                            : pm.destructive,
                                      ),
                                    ),
                                    title: Text(
                                      '${tx.partyName}  •  ${tx.entryNature.displayName}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      '${_dateFmt.format(tx.date)} • ${tx.paymentMode} • ${tx.firmName} • ${tx.transactionName}',
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          color: pm.mutedForeground),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: Text(
                                      '${isCredit ? "+" : "-"} ${_currencyFmt.format(amt)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        color: isCredit
                                            ? pm.success
                                            : pm.destructive,
                                      ),
                                    ),
                                  );
                                },
                              ),
              ),
              const SizedBox(height: 12),

              // Export Footer
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: (_isExporting || rows.isEmpty)
                        ? null
                        : () => _exportExcel(rows),
                    icon: const Icon(LucideIcons.sheet, size: 16),
                    label: const Text('Export Excel'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: (_isExporting || rows.isEmpty)
                        ? null
                        : () => _exportPdf(rows),
                    style: FilledButton.styleFrom(backgroundColor: pm.primary),
                    icon: _isExporting
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(LucideIcons.fileText, size: 16),
                    label: const Text('Export PDF'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterDropdown({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String> onChanged,
    required PmTokens pm,
    double width = 140,
  }) {
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        isDense: true,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(fontSize: 11.5),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: pm.border),
          ),
        ),
        items: items
            .map((e) => DropdownMenuItem(
                  value: e,
                  child: Text(
                    e == 'ALL' ? 'All' : e,
                    style: const TextStyle(fontSize: 12.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ))
            .toList(),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

class _MiniKpi extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniKpi({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: Color(0xFF64748B),
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}
