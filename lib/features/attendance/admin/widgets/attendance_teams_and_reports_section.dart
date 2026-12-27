// lib/features/attendance/admin/widgets/attendance_teams_and_reports_section.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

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
          'Delete team "${team['name']}"? Members will revert to their default office location rule and independent check-in.',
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

    return Container(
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
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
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
            'Assign users to a specific office or allow check-in anywhere (GPS captured). Optionally assign a team leader to handle check-in & check-out for all members.',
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
                  final leaderName = team['leader_name']?.toString();
                  final hasLeader =
                      leaderName != null && leaderName.trim().isNotEmpty;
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
                                crossAxisAlignment: WrapCrossAlignment.center,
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
                                      borderRadius: BorderRadius.circular(8),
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
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: hasLeader
                                          ? const Color(0xFFFEF3C7)
                                          : c.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      hasLeader
                                          ? 'Leader: $leaderName'
                                          : 'No leader · Self check-in',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: hasLeader
                                            ? const Color(0xFFB45309)
                                            : c.onSurfaceVariant,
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
                                    fontSize: 12, color: c.onSurfaceVariant),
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
  bool _showSelectedOnly = false;

  bool _allowAnywhere = false;
  String? _officeId;
  String? _leaderId;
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
        (widget.offices.isNotEmpty
            ? widget.offices.first['id']?.toString()
            : null);
    final rawLeader = t?['leader_id']?.toString();
    _leaderId =
        rawLeader != null && rawLeader.isNotEmpty ? rawLeader : null;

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

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
    if (parts.isEmpty) return '?';
    return parts.take(2).map((s) => s[0].toUpperCase()).join();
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
        'leader_id': _leaderId,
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

  Widget _sectionCard(ColorScheme c, {required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _sectionLabel(IconData icon, String text, ColorScheme c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 15, color: c.primary),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: c.onSurface,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsPanel(ColorScheme c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionCard(c, children: [
          _sectionLabel(LucideIcons.users, 'TEAM DETAILS', c),
          TextFormField(
            controller: _nameCtrl,
            decoration: InputDecoration(
              labelText: 'Team Name *',
              hintText: 'e.g. Field Sales, Site Workers',
              isDense: true,
              filled: true,
              fillColor: c.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Required' : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _descCtrl,
            maxLines: 2,
            minLines: 1,
            decoration: InputDecoration(
              labelText: 'Description (Optional)',
              hintText: 'Short note about this team',
              isDense: true,
              filled: true,
              fillColor: c.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        _sectionCard(c, children: [
          _sectionLabel(LucideIcons.shieldCheck, 'TEAM LEADER', c),
          DropdownButtonFormField<String?>(
            initialValue:
                widget.staff.any((s) => s['id']?.toString() == _leaderId)
                    ? _leaderId
                    : null,
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: c.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text(
                  'No leader — self check-in',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13),
                ),
              ),
              ...widget.staff.map((s) => DropdownMenuItem<String?>(
                    value: s['id'].toString(),
                    child: Text(
                      '${s['full_name'] ?? 'Staff'} (${s['role'] ?? ''})',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  )),
            ],
            onChanged: (v) => setState(() => _leaderId = v),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: _leaderId != null
                  ? const Color(0xFFFEF3C7)
                  : c.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _leaderId != null
                      ? LucideIcons.info
                      : LucideIcons.circleCheck,
                  size: 14,
                  color: _leaderId != null
                      ? const Color(0xFFB45309)
                      : c.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _leaderId != null
                        ? 'Only this leader can check in & out each member individually.'
                        : 'Each member will check in & out independently.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: _leaderId != null
                          ? const Color(0xFF92400E)
                          : c.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 12),
        _sectionCard(c, children: [
          _sectionLabel(LucideIcons.mapPin, 'CHECK-IN LOCATION RULE', c),
          Row(
            children: [
              Expanded(
                child: _ModePill(
                  icon: LucideIcons.building2,
                  label: 'Office',
                  selected: !_allowAnywhere,
                  onTap: () => setState(() => _allowAnywhere = false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ModePill(
                  icon: LucideIcons.globe,
                  label: 'Anywhere',
                  selected: _allowAnywhere,
                  onTap: () => setState(() => _allowAnywhere = true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!_allowAnywhere && widget.offices.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: widget.offices
                      .any((o) => o['id']?.toString() == _officeId)
                  ? _officeId
                  : widget.offices.first['id']?.toString(),
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Default Office',
                isDense: true,
                filled: true,
                fillColor: c.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              items: widget.offices
                  .map((o) => DropdownMenuItem(
                        value: o['id'].toString(),
                        child: Text(
                          o['name']?.toString() ?? 'Office',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _officeId = v),
            )
          else
            Text(
              'GPS coordinates are captured & stored on every check-in and check-out.',
              style: TextStyle(fontSize: 11.5, color: c.onSurfaceVariant),
            ),
        ]),
      ],
    );
  }

  Widget _buildMembersPanel(ColorScheme c) {
    final q = _memberSearch.trim().toLowerCase();
    final filteredStaff = widget.staff.where((s) {
      final sid = s['id'].toString();
      if (_showSelectedOnly && !_members.containsKey(sid)) return false;
      if (q.isEmpty) return true;
      return '${s['full_name']} ${s['code'] ?? ''} ${s['role'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    final selectedStaff = widget.staff
        .where((s) => _members.containsKey(s['id'].toString()))
        .toList();

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceContainerHighest.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.userCheck, size: 15, color: c.primary),
                    const SizedBox(width: 6),
                    const Text(
                      'TEAM MEMBERS',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${_members.length} selected',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: c.primary,
                        ),
                      ),
                    ),
                    const Spacer(),
                    ChoiceChip(
                      label: const Text('Selected',
                          style: TextStyle(fontSize: 11)),
                      selected: _showSelectedOnly,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      onSelected: (v) =>
                          setState(() => _showSelectedOnly = v),
                    ),
                  ],
                ),
                if (selectedStaff.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final s in selectedStaff)
                        InputChip(
                          visualDensity: VisualDensity.compact,
                          backgroundColor: c.surface,
                          label: Text(
                            s['full_name']?.toString() ?? 'Staff',
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                          onDeleted: () => setState(
                              () => _members.remove(s['id'].toString())),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                TextField(
                  decoration: InputDecoration(
                    hintText: 'Search staff by name or role...',
                    prefixIcon: const Icon(LucideIcons.search, size: 17),
                    isDense: true,
                    filled: true,
                    fillColor: c.surface,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: c.outlineVariant),
                    ),
                  ),
                  onChanged: (v) => setState(() => _memberSearch = v),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: filteredStaff.isEmpty
                ? Center(
                    child: Text(
                      _showSelectedOnly
                          ? 'No members selected yet.'
                          : 'No matching staff found.',
                      style: TextStyle(
                          fontSize: 12.5, color: c.onSurfaceVariant),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    itemCount: filteredStaff.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: 4),
                    itemBuilder: (_, i) {
                      final s = filteredStaff[i];
                      final sid = s['id'].toString();
                      final isIn = _members.containsKey(sid);
                      final isLeader = _leaderId == sid;
                      final memberCfg = _members[sid];
                      final mode = memberCfg?['check_in_mode'] ?? 'team';
                      final name = s['full_name']?.toString() ?? 'Staff';

                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        decoration: BoxDecoration(
                          color: isIn
                              ? c.primary.withValues(alpha: 0.06)
                              : c.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isIn
                                ? c.primary.withValues(alpha: 0.4)
                                : c.outlineVariant.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Column(
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                setState(() {
                                  if (isIn) {
                                    _members.remove(sid);
                                  } else {
                                    _members[sid] = {
                                      'check_in_mode': 'team',
                                      'office_location_id': _officeId,
                                    };
                                  }
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: isIn,
                                      visualDensity: VisualDensity.compact,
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
                                    CircleAvatar(
                                      radius: 15,
                                      backgroundColor: isLeader
                                          ? const Color(0xFFFEF3C7)
                                          : c.primaryContainer,
                                      child: Text(
                                        _initials(name),
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: isLeader
                                              ? const Color(0xFFB45309)
                                              : c.primary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  name,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                              if (isLeader) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: const Color(
                                                        0xFFFEF3C7),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                  ),
                                                  child: const Text(
                                                    'Leader',
                                                    style: TextStyle(
                                                      fontSize: 9.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Color(0xFFB45309),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          Text(
                                            s['role']?.toString() ?? '',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: c.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (isIn)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                    12, 0, 12, 10),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: DropdownButtonFormField<String>(
                                        initialValue: mode,
                                        isDense: true,
                                        decoration: InputDecoration(
                                          labelText: 'Override rule',
                                          isDense: true,
                                          filled: true,
                                          fillColor: c.surface,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 7),
                                          border: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                        ),
                                        items: const [
                                          DropdownMenuItem(
                                              value: 'team',
                                              child: Text('Follow Team Rule',
                                                  style: TextStyle(
                                                      fontSize: 12))),
                                          DropdownMenuItem(
                                              value: 'anywhere',
                                              child: Text(
                                                  'Anywhere (GPS saved)',
                                                  style: TextStyle(
                                                      fontSize: 12))),
                                          DropdownMenuItem(
                                              value: 'office',
                                              child: Text('Specific Office',
                                                  style: TextStyle(
                                                      fontSize: 12))),
                                        ],
                                        onChanged: (v) {
                                          if (v == null) return;
                                          setState(() {
                                            _members[sid]!['check_in_mode'] =
                                                v;
                                            if (v == 'office' &&
                                                _members[sid]![
                                                        'office_location_id'] ==
                                                    null &&
                                                widget.offices.isNotEmpty) {
                                              _members[sid]![
                                                      'office_location_id'] =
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
                                          initialValue: widget.offices.any(
                                                  (o) =>
                                                      o['id'].toString() ==
                                                      memberCfg?[
                                                          'office_location_id'])
                                              ? memberCfg![
                                                  'office_location_id']
                                              : widget.offices.first['id']
                                                  .toString(),
                                          isDense: true,
                                          decoration: InputDecoration(
                                            labelText: 'Office',
                                            isDense: true,
                                            filled: true,
                                            fillColor: c.surface,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 7),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          items: widget.offices
                                              .map((o) => DropdownMenuItem(
                                                    value: o['id'].toString(),
                                                    child: Text(
                                                      o['name']?.toString() ??
                                                          'Office',
                                                      overflow: TextOverflow
                                                          .ellipsis,
                                                      style: const TextStyle(
                                                          fontSize: 12),
                                                    ),
                                                  ))
                                              .toList(),
                                          onChanged: (v) {
                                            setState(() {
                                              _members[sid]![
                                                  'office_location_id'] = v;
                                            });
                                          },
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final screen = MediaQuery.sizeOf(context);
    final wide = screen.width >= 760;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: EdgeInsets.symmetric(
        horizontal: wide ? 32 : 12,
        vertical: wide ? 24 : 16,
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: wide ? 920 : 540,
          maxHeight: screen.height * 0.88,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              // Clean Header Bar
              Container(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
                decoration: BoxDecoration(
                  color: c.surface,
                  border:
                      Border(bottom: BorderSide(color: c.outlineVariant)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(LucideIcons.usersRound,
                          color: c.primary, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.team != null
                                ? 'Edit Team'
                                : 'Create Attendance Team',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Configure team leader, check-in rule, and members',
                            style: TextStyle(
                              fontSize: 12,
                              color: c.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      icon: const Icon(LucideIcons.x, size: 20),
                    ),
                  ],
                ),
              ),

              // Body: 2-column on desktop, stacked scrollable on mobile
              Expanded(
                child: wide
                    ? Padding(
                        padding: const EdgeInsets.all(18),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: 340,
                              child: SingleChildScrollView(
                                child: _buildSettingsPanel(c),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(child: _buildMembersPanel(c)),
                          ],
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildSettingsPanel(c),
                            const SizedBox(height: 14),
                            SizedBox(
                              height: 360,
                              child: _buildMembersPanel(c),
                            ),
                          ],
                        ),
                      ),
              ),

              // Sticky Footer Bar
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 12),
                decoration: BoxDecoration(
                  color: c.surface,
                  border: Border(top: BorderSide(color: c.outlineVariant)),
                ),
                child: Row(
                  children: [
                    Text(
                      '${_members.length} member${_members.length == 1 ? '' : 's'} assigned',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(LucideIcons.check, size: 16),
                      label: Text(_saving ? 'Saving...' : 'Save Team'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? c.primary : c.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? c.primary : c.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 15, color: selected ? c.onPrimary : c.onSurfaceVariant),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? c.onPrimary : c.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
