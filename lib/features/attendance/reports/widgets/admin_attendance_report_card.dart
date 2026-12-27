// lib/features/attendance/reports/widgets/admin_attendance_report_card.dart

import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/widgets/export_preview_dialog.dart';
import '../../../../core/widgets/pdf_preview_screen.dart';
import '../../providers/attendance_providers.dart';
import '../../repositories/attendance_repository.dart';

class AdminAttendanceReportCard extends ConsumerStatefulWidget {
  final List<Json>? staff;
  const AdminAttendanceReportCard({super.key, this.staff});

  @override
  ConsumerState<AdminAttendanceReportCard> createState() =>
      _AdminAttendanceReportCardState();
}

class _AdminAttendanceReportCardState
    extends ConsumerState<AdminAttendanceReportCard> {
  final _dateFmt = DateFormat('dd MMM yyyy');
  final _pdfDateFmt = DateFormat('dd/MM/yyyy');
  final _timeFmt = DateFormat('h:mm a');

  DateTime _fromDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _toDate = DateTime.now();
  String? _selectedEmployeeId; // null = All Users
  bool _loading = false;
  List<Json>? _rows;

  List<Json> _resolveStaff() {
    if (widget.staff != null) return widget.staff!;
    final setup = ref.watch(attendanceSetupProvider).asData?.value;
    if (setup == null || setup['staff'] == null) return const [];
    return mapRows(setup['staff']);
  }

  String _formatClock(dynamic raw) {
    if (raw == null) return '-';
    final parsed = DateTime.tryParse(raw.toString());
    if (parsed == null) return '-';
    return _timeFmt.format(officeTime(parsed));
  }

  String _formatLocation(Json r) {
    final addr = r['check_in_address']?.toString();
    final lat = r['check_in_lat'];
    final lng = r['check_in_lng'];
    if (addr != null && addr.isNotEmpty) return addr;
    if (lat != null && lng != null) return '$lat, $lng';
    return r['office_name']?.toString() ?? '-';
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(start: _fromDate, end: _toDate),
    );
    if (picked != null) {
      setState(() {
        _fromDate = picked.start;
        _toDate = picked.end;
      });
    }
  }

  Future<List<Json>> _fetchReport() async {
    setState(() => _loading = true);
    try {
      final rows = await ref.read(attendanceRepositoryProvider).adminReport(
            _fromDate,
            _toDate,
            employeeId: _selectedEmployeeId,
          );
      if (mounted) setState(() => _rows = rows);
      return rows;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(attendanceMessage(e))),
        );
      }
      return const [];
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _scopeLabel(List<Json> staff) {
    if (_selectedEmployeeId == null) return 'All Users';
    final match = staff
        .where((s) => s['id'].toString() == _selectedEmployeeId)
        .firstOrNull;
    return match?['full_name']?.toString() ?? 'Selected User';
  }

  Future<void> _exportPdf(List<Json> staff) async {
    final rows = _rows ?? await _fetchReport();
    if (rows.isEmpty || !mounted) return;

    final doc = pw.Document();
    final scope = _scopeLabel(staff);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(22),
        header: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Attendance Report — $scope',
                    style: pw.TextStyle(
                        fontSize: 15, fontWeight: pw.FontWeight.bold)),
                pw.Text(
                  '${_pdfDateFmt.format(_fromDate)} to ${_pdfDateFmt.format(_toDate)}',
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
              ],
            ),
            pw.SizedBox(height: 4),
            pw.Divider(color: PdfColors.grey400, thickness: 0.8),
          ],
        ),
        build: (ctx) => [
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            headerDecoration:
                const pw.BoxDecoration(color: PdfColor(0.12, 0.16, 0.22)),
            headerStyle: pw.TextStyle(
                fontSize: 7.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white),
            cellStyle: const pw.TextStyle(fontSize: 7.2),
            oddRowDecoration:
                const pw.BoxDecoration(color: PdfColor(0.97, 0.98, 0.99)),
            headers: [
              'Date',
              'Employee',
              'Check In',
              'Check Out',
              'Hours',
              'Status',
              'Check-in Location / GPS',
            ],
            data: rows.map((r) {
              final mins = (r['total_working_minutes'] as num?)?.toInt() ?? 0;
              return [
                r['attendance_date']?.toString() ?? '-',
                r['employee_name']?.toString() ?? '-',
                _formatClock(r['check_in_time']),
                _formatClock(r['check_out_time']),
                '${mins ~/ 60}h ${(mins % 60).toString().padLeft(2, "0")}m',
                (r['status']?.toString() ?? '-').toUpperCase(),
                _formatLocation(r),
              ];
            }).toList(),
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
              'Attendance_${scope.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')}_${DateFormat('yyyyMMdd').format(_fromDate)}_${DateFormat('yyyyMMdd').format(_toDate)}.pdf',
        ),
      ),
    );
  }

  Future<void> _exportExcel(List<Json> staff) async {
    final rows = _rows ?? await _fetchReport();
    if (rows.isEmpty || !mounted) return;

    final wb = xl.Excel.createExcel();
    const sheetName = 'Attendance Report';
    final sheet = wb[sheetName];
    wb.setDefaultSheet(sheetName);
    if (wb.sheets.containsKey('Sheet1')) wb.delete('Sheet1');

    sheet.appendRow([
      xl.TextCellValue('Date'),
      xl.TextCellValue('Employee'),
      xl.TextCellValue('Code'),
      xl.TextCellValue('Check In (IST)'),
      xl.TextCellValue('Check Out (IST)'),
      xl.TextCellValue('Working Hours'),
      xl.TextCellValue('Overtime (Min)'),
      xl.TextCellValue('Status'),
      xl.TextCellValue('Check-in Address'),
      xl.TextCellValue('Check-in Lat'),
      xl.TextCellValue('Check-in Lng'),
      xl.TextCellValue('Check-out Lat'),
      xl.TextCellValue('Check-out Lng'),
    ]);

    for (final r in rows) {
      final mins = (r['total_working_minutes'] as num?)?.toInt() ?? 0;
      sheet.appendRow([
        xl.TextCellValue(r['attendance_date']?.toString() ?? ''),
        xl.TextCellValue(r['employee_name']?.toString() ?? ''),
        xl.TextCellValue(r['employee_code']?.toString() ?? ''),
        xl.TextCellValue(_formatClock(r['check_in_time'])),
        xl.TextCellValue(_formatClock(r['check_out_time'])),
        xl.TextCellValue(
            '${mins ~/ 60}h ${(mins % 60).toString().padLeft(2, "0")}m'),
        xl.IntCellValue((r['overtime_minutes'] as num?)?.toInt() ?? 0),
        xl.TextCellValue((r['status']?.toString() ?? '').toUpperCase()),
        xl.TextCellValue(r['check_in_address']?.toString() ?? ''),
        xl.TextCellValue(r['check_in_lat']?.toString() ?? ''),
        xl.TextCellValue(r['check_in_lng']?.toString() ?? ''),
        xl.TextCellValue(r['check_out_lat']?.toString() ?? ''),
        xl.TextCellValue(r['check_out_lng']?.toString() ?? ''),
      ]);
    }

    final bytes = Uint8List.fromList(wb.encode() ?? const []);
    final scope = _scopeLabel(staff).replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
    final fileName =
        'Attendance_${scope}_${DateFormat('yyyyMMdd').format(_fromDate)}_${DateFormat('yyyyMMdd').format(_toDate)}.xlsx';
    final previewRows = rows.map((r) {
      final mins = (r['total_working_minutes'] as num?)?.toInt() ?? 0;
      return <String>[
        r['attendance_date']?.toString() ?? '',
        r['employee_name']?.toString() ?? '',
        r['employee_code']?.toString() ?? '',
        _formatClock(r['check_in_time']),
        _formatClock(r['check_out_time']),
        '${mins ~/ 60}h ${(mins % 60).toString().padLeft(2, "0")}m',
        '${(r['overtime_minutes'] as num?)?.toInt() ?? 0}',
        (r['status']?.toString() ?? '').toUpperCase(),
        r['check_in_address']?.toString() ?? '',
        r['check_in_lat']?.toString() ?? '',
        r['check_in_lng']?.toString() ?? '',
        r['check_out_lat']?.toString() ?? '',
        r['check_out_lng']?.toString() ?? '',
      ];
    }).toList();
    if (!mounted) return;
    await ExportPreviewDialog.show(
      context,
      title: 'Attendance Report — ${_scopeLabel(staff)}',
      fileName: fileName,
      headers: const [
        'Date',
        'Employee',
        'Code',
        'Check In (IST)',
        'Check Out (IST)',
        'Working Hours',
        'Overtime (Min)',
        'Status',
        'Check-in Address',
        'Check-in Lat',
        'Check-in Lng',
        'Check-out Lat',
        'Check-out Lng',
      ],
      rows: previewRows,
      fileBytes: bytes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final staff = _resolveStaff();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.fileSpreadsheet, size: 19, color: c.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Attendance Reports (Any Date Range)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Generate PDF or Excel reports for an individual user or all users across any custom date range, including captured GPS locations.',
            style: TextStyle(fontSize: 12, color: c.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _pickRange,
                icon: const Icon(LucideIcons.calendarRange, size: 16),
                label: Text(
                  '${_dateFmt.format(_fromDate)}  →  ${_dateFmt.format(_toDate)}',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String?>(
                  initialValue: staff.any(
                          (s) => s['id'].toString() == _selectedEmployeeId)
                      ? _selectedEmployeeId
                      : null,
                  isExpanded: true,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'User Scope',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Users', style: TextStyle(fontSize: 13)),
                    ),
                    ...staff.map((s) => DropdownMenuItem<String?>(
                          value: s['id'].toString(),
                          child: Text(
                            s['full_name']?.toString() ?? 'Staff',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        )),
                  ],
                  onChanged: (v) => setState(() {
                    _selectedEmployeeId = v;
                    _rows = null;
                  }),
                ),
              ),
              FilledButton.icon(
                onPressed: _loading ? null : _fetchReport,
                icon: _loading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(LucideIcons.search, size: 16),
                label: Text(_loading ? 'Loading...' : 'Load'),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : () => _exportExcel(staff),
                icon: const Icon(LucideIcons.sheet, size: 16),
                label: const Text('Excel'),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : () => _exportPdf(staff),
                icon: const Icon(LucideIcons.fileText, size: 16),
                label: const Text('PDF'),
              ),
            ],
          ),
          if (_rows != null) ...[
            const SizedBox(height: 12),
            Text(
              'Loaded ${_rows!.length} record${_rows!.length == 1 ? '' : 's'} for ${_scopeLabel(staff)}.',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: c.primary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
