// lib/features/attendance/admin/widgets/attendance_teams_and_reports_section.dart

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
import '../../providers/attendance_providers.dart';
import '../../repositories/attendance_repository.dart';

final attendanceTeamsProvider =
    FutureProvider.autoDispose<List<Json>>((ref) async {
  return ref.watch(attendanceRepositoryProvider).teamsList();
});

class AttendanceTeamsAndReportsSection extends ConsumerStatefulWidget {
  final List<Json> offices;
  final List<Json> staff;

  const AttendanceTeamsAndReportsSection({
    super.key,
    required this.offices,
    required this.staff,
  });

  @override
  ConsumerState<AttendanceTeamsAndReportsSection> createState() =>
      _AttendanceTeamsAndReportsSectionState();
}

class _AttendanceTeamsAndReportsSectionState
    extends ConsumerState<AttendanceTeamsAndReportsSection> {
  Future<void> _openTeamDialog([Json? team]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TeamFormDialog(
        team: team,
        offices: widget.offices,
        staff: widget.staff,
      ),
    );
    if (saved == true && mounted) {
      ref.invalidate(attendanceTeamsProvider);
      ref.invalidate(attendanceHomeProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Team saved successfully.'),
        ),
      );
    }
  }

  Future<void> _deleteTeam(Json team) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Team?'),
        content: Text(
          'Delete team "${team['name']}"? Members will revert to their default office location rule.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref
          .read(attendanceRepositoryProvider)
          .deleteTeam(team['id'].toString());
      ref.invalidate(attendanceTeamsProvider);
      ref.invalidate(attendanceHomeProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(attendanceMessage(e))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final teamsAsync = ref.watch(attendanceTeamsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── TEAMS MANAGEMENT CARD ───────────────────────────────
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.users, size: 19, color: c.primary),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Teams & Check-in Locations',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _openTeamDialog(),
                    icon: const Icon(Icons.group_add_outlined, size: 17),
                    label: const Text('New Team'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Assign users to a specific office from the Offices list, or allow check-in anywhere (GPS coordinates are always captured & stored).',
                style: TextStyle(fontSize: 12, color: c.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              teamsAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(12),
                  child: LinearProgressIndicator(),
                ),
                error: (e, _) => Text(
                  'Teams unavailable: ${attendanceMessage(e)}',
                  style: TextStyle(fontSize: 12.5, color: c.error),
                ),
                data: (teams) {
                  if (teams.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No teams created yet. Click "New Team" to organize staff check-in rules.',
                        style:
                            TextStyle(fontSize: 12.5, color: c.onSurfaceVariant),
                      ),
                    );
                  }
                  return Column(
                    children: teams.map((team) {
                      final anywhere = team['allow_anywhere'] == true;
                      final members = mapRows(team['members'] ?? []);
                      final ruleText = anywhere
                          ? 'Check-in Anywhere (GPS captured)'
                          : 'Office: ${team['office_name'] ?? 'Default'}';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: c.surfaceContainerHighest.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: c.outlineVariant),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        team['name']?.toString() ?? 'Team',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: anywhere
                                              ? const Color(0xFFDCFCE7)
                                              : const Color(0xFFEFF6FF),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          ruleText,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: anywhere
                                                ? const Color(0xFF15803D)
                                                : const Color(0xFF1D4ED8),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${members.length} member${members.length == 1 ? '' : 's'}'
                                    '${(team['description']?.toString() ?? '').isNotEmpty ? ' · ${team['description']}' : ''}',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: c.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(LucideIcons.pencil, size: 17),
                              tooltip: 'Edit team',
                              onPressed: () => _openTeamDialog(team),
                            ),
                            IconButton(
                              icon: Icon(LucideIcons.trash2,
                                  size: 17, color: c.error),
                              tooltip: 'Delete team',
                              onPressed: () => _deleteTeam(team),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ),
        ),

        // ── ADMIN DATE-RANGE REPORTS CARD ───────────────────────
        _AdminAttendanceReportCard(staff: widget.staff),
      ],
    );
  }
}

// ── TEAM CREATE / EDIT DIALOG ────────────────────────────────────
class _TeamFormDialog extends ConsumerStatefulWidget {
  final Json? team;
  final List<Json> offices;
  final List<Json> staff;

  const _TeamFormDialog({
    this.team,
    required this.offices,
    required this.staff,
  });

  @override
  ConsumerState<_TeamFormDialog> createState() => _TeamFormDialogState();
}

class _TeamFormDialogState extends ConsumerState<_TeamFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  String _memberSearch = '';

  bool _allowAnywhere = false;
  String? _officeId;
  bool _saving = false;

  // Map employee_id -> { 'check_in_mode': 'team'|'office'|'anywhere', 'office_location_id': String? }
  final Map<String, Map<String, String?>> _members = {};

  @override
  void initState() {
    super.initState();
    final t = widget.team;
    _nameCtrl = TextEditingController(text: t?['name']?.toString() ?? '');
    _descCtrl =
        TextEditingController(text: t?['description']?.toString() ?? '');
    _allowAnywhere = t?['allow_anywhere'] == true;
    _officeId = t?['office_location_id']?.toString() ??
        (widget.offices.isNotEmpty ? widget.offices.first['id']?.toString() : null);

    if (t != null) {
      for (final m in mapRows(t['members'] ?? [])) {
        final eid = m['employee_id']?.toString();
        if (eid != null && eid.isNotEmpty) {
          _members[eid] = {
            'check_in_mode': m['check_in_mode']?.toString() ?? 'team',
            'office_location_id': m['office_location_id']?.toString(),
          };
        }
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_allowAnywhere && (_officeId == null || _officeId!.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                Text('Select an office location or enable Check-in Anywhere.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final payload = <String, dynamic>{
        if (widget.team?['id'] != null) 'id': widget.team!['id'],
        'name': _nameCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'allow_anywhere': _allowAnywhere,
        'office_location_id': _allowAnywhere ? null : _officeId,
        'members': _members.entries
            .map((e) => {
                  'employee_id': e.key,
                  'check_in_mode': e.value['check_in_mode'] ?? 'team',
                  'office_location_id': e.value['check_in_mode'] == 'office'
                      ? e.value['office_location_id']
                      : null,
                })
            .toList(),
      };
      await ref.read(attendanceRepositoryProvider).saveTeam(payload);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(attendanceMessage(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _memberSearch.trim().toLowerCase();
    final filteredStaff = widget.staff.where((s) {
      if (q.isEmpty) return true;
      return '${s['full_name']} ${s['code'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        widget.team != null ? 'Edit Team' : 'Create Attendance Team',
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      content: SizedBox(
        width: 560,
        height: 520,
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Team Name *',
                  hintText: 'e.g. Field Sales, Pune Office',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Description (Optional)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Default: Allow Check-in Anywhere',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                subtitle: const Text(
                  'GPS location is still captured & stored on every punch',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: _allowAnywhere,
                onChanged: (v) => setState(() => _allowAnywhere = v),
              ),
              if (!_allowAnywhere && widget.offices.isNotEmpty) ...[
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  initialValue: widget.offices
                          .any((o) => o['id']?.toString() == _officeId)
                      ? _officeId
                      : widget.offices.first['id']?.toString(),
                  decoration: const InputDecoration(
                    labelText: 'Default Office Location',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: widget.offices
                      .map((o) => DropdownMenuItem(
                            value: o['id'].toString(),
                            child: Text(o['name']?.toString() ?? 'Office'),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _officeId = v),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Team Members (${_members.length} selected)',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Search staff to add...',
                  prefixIcon: Icon(Icons.search, size: 18),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _memberSearch = v),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: ListView.builder(
                  itemCount: filteredStaff.length,
                  itemBuilder: (_, i) {
                    final s = filteredStaff[i];
                    final sid = s['id'].toString();
                    final isIn = _members.containsKey(sid);
                    final memberCfg = _members[sid];
                    final mode = memberCfg?['check_in_mode'] ?? 'team';

                    return Column(
                      children: [
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: isIn,
                          title: Text(
                            s['full_name']?.toString() ?? 'Staff',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            s['role']?.toString() ?? '',
                            style: const TextStyle(fontSize: 11),
                          ),
                          onChanged: (checked) {
                            setState(() {
                              if (checked == true) {
                                _members[sid] = {
                                  'check_in_mode': 'team',
                                  'office_location_id': _officeId,
                                };
                              } else {
                                _members.remove(sid);
                              }
                            });
                          },
                        ),
                        if (isIn)
                          Padding(
                            padding: const EdgeInsets.only(
                                left: 36, right: 4, bottom: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    initialValue: mode,
                                    isDense: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Check-in rule',
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8),
                                      border: OutlineInputBorder(),
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                          value: 'team',
                                          child: Text('Follow Team Rule',
                                              style: TextStyle(fontSize: 12))),
                                      DropdownMenuItem(
                                          value: 'anywhere',
                                          child: Text('Anywhere (GPS saved)',
                                              style: TextStyle(fontSize: 12))),
                                      DropdownMenuItem(
                                          value: 'office',
                                          child: Text('Specific Office',
                                              style: TextStyle(fontSize: 12))),
                                    ],
                                    onChanged: (v) {
                                      if (v == null) return;
                                      setState(() {
                                        _members[sid]!['check_in_mode'] = v;
                                        if (v == 'office' &&
                                            _members[sid]![
                                                    'office_location_id'] ==
                                                null &&
                                            widget.offices.isNotEmpty) {
                                          _members[sid]!['office_location_id'] =
                                              widget.offices.first['id']
                                                  .toString();
                                        }
                                      });
                                    },
                                  ),
                                ),
                                if (mode == 'office' &&
                                    widget.offices.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: DropdownButtonFormField<String>(
                                      initialValue: widget.offices.any((o) =>
                                              o['id'].toString() ==
                                              memberCfg?['office_location_id'])
                                          ? memberCfg!['office_location_id']
                                          : widget.offices.first['id']
                                              .toString(),
                                      isDense: true,
                                      decoration: const InputDecoration(
                                        labelText: 'Office',
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 8),
                                        border: OutlineInputBorder(),
                                      ),
                                      items: widget.offices
                                          .map((o) => DropdownMenuItem(
                                                value: o['id'].toString(),
                                                child: Text(
                                                  o['name']?.toString() ??
                                                      'Office',
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                      fontSize: 12),
                                                ),
                                              ))
                                          .toList(),
                                      onChanged: (v) {
                                        setState(() {
                                          _members[sid]!['office_location_id'] =
                                              v;
                                        });
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        const Divider(height: 1),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving...' : 'Save Team'),
        ),
      ],
    );
  }
}

// ── ADMIN DATE-RANGE REPORT CARD (INDIVIDUAL OR ALL USERS) ───────
class _AdminAttendanceReportCard extends ConsumerStatefulWidget {
  final List<Json> staff;
  const _AdminAttendanceReportCard({required this.staff});

  @override
  ConsumerState<_AdminAttendanceReportCard> createState() =>
      _AdminAttendanceReportCardState();
}

class _AdminAttendanceReportCardState
    extends ConsumerState<_AdminAttendanceReportCard> {
  final _dateFmt = DateFormat('dd MMM yyyy');
  final _pdfDateFmt = DateFormat('dd/MM/yyyy');
  final _timeFmt = DateFormat('h:mm a');

  DateTime _fromDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _toDate = DateTime.now();
  String? _selectedEmployeeId; // null = All Users
  bool _loading = false;
  List<Json>? _rows;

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

  String _scopeLabel() {
    if (_selectedEmployeeId == null) return 'All Users';
    final match = widget.staff
        .where((s) => s['id'].toString() == _selectedEmployeeId)
        .firstOrNull;
    return match?['full_name']?.toString() ?? 'Selected User';
  }

  Future<void> _exportPdf() async {
    final rows = _rows ?? await _fetchReport();
    if (rows.isEmpty || !mounted) return;

    final doc = pw.Document();
    final scope = _scopeLabel();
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

  Future<void> _exportExcel() async {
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
    final scope = _scopeLabel().replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
    await Printing.sharePdf(
      bytes: bytes,
      filename:
          'Attendance_${scope}_${DateFormat('yyyyMMdd').format(_fromDate)}_${DateFormat('yyyyMMdd').format(_toDate)}.xlsx',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;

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
                  initialValue: _selectedEmployeeId,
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
                    ...widget.staff.map((s) => DropdownMenuItem<String?>(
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
                onPressed: _loading ? null : _exportExcel,
                icon: const Icon(LucideIcons.sheet, size: 16),
                label: const Text('Excel'),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : _exportPdf,
                icon: const Icon(LucideIcons.fileText, size: 16),
                label: const Text('PDF'),
              ),
            ],
          ),
          if (_rows != null) ...[
            const SizedBox(height: 12),
            Text(
              'Loaded ${_rows!.length} record${_rows!.length == 1 ? '' : 's'} for ${_scopeLabel()}.',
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
