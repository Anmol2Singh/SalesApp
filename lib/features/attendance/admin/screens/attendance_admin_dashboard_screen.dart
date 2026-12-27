part of '../../widgets/attendance_workspace.dart';

class AttendanceAdminDashboardScreen extends ConsumerStatefulWidget {
  final AttendanceHome home;
  const AttendanceAdminDashboardScreen(this.home, {super.key});
  @override
  ConsumerState<AttendanceAdminDashboardScreen> createState() => _SetupState();
}

class _SetupState extends ConsumerState<AttendanceAdminDashboardScreen> {
  String query = '';
  Future<void> _edit(String action, Json data, [Json? item]) async {
    final result = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _SetupDialog(action, data, item, widget.home.employee.id));
    if (!mounted || result != true) return;
    ref.invalidate(attendanceSetupProvider);
    if (item != null &&
        (action != 'assign' || item['id'] == widget.home.employee.id)) {
      ref.invalidate(attendanceHomeProvider);
    }
    _message(context, 'Attendance setup saved.');
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.home.admin) return const _Notice('Admin access required.');
    final setup = ref.watch(attendanceSetupProvider);
    Widget editButton(String action, Json item, Json data) => IconButton(
          tooltip: 'Edit $action',
          icon: Icon(LucideIcons.pencil,
              size: 18, color: Theme.of(context).colorScheme.primary),
          onPressed: () => _edit(action, data, item),
        );
    return setup.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _Notice(attendanceMessage(e),
            retry: () => ref.invalidate(attendanceSetupProvider)),
        data: (data) {
          final offices = mapRows(data['offices']);
          final shifts = mapRows(data['shifts']);
          final staff = mapRows(data['staff']);
          final names = {
            for (final row in [...offices, ...shifts, ...staff])
              row['id']: row['name'] ?? row['full_name']
          };
          final filtered = staff
              .where((e) => '${e['full_name']} ${e['code'] ?? ''}'
                  .toLowerCase()
                  .contains(query))
              .toList();
          return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: filtered.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Panel([
                          _title('Offices'),
                          if (offices.isEmpty)
                            const Text(
                                'Add a verified office location to enable check-in.'),
                          for (final o in offices)
                            ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(o['name']),
                                trailing: editButton('office', o, data),
                                subtitle: Text(
                                    '${o['address']}\n${o['latitude']}, ${o['longitude']} · ${o['geofence_radius_meters']} m · Off: ${OfficeLocation.fromJson(o).offDaysLabel}')),
                          TextButton.icon(
                              onPressed: () => _edit('office', data),
                              icon: const Icon(Icons.add_location_alt_outlined),
                              label: const Text('Add office')),
                        ]),
                        _Panel([
                          _title('Shifts · IST'),
                          for (final s in shifts)
                            ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(s['name']),
                                trailing: editButton('shift', s, data),
                                subtitle:
                                    Text(EmployeeShift.fromJson(s).schedule)),
                          TextButton.icon(
                              onPressed: () => _edit('shift', data),
                              icon: const Icon(Icons.more_time),
                              label: const Text('Add shift')),
                        ]),
                        AttendanceTeamsAndReportsSection(
                          offices: offices,
                          staff: staff,
                        ),
                        _title('Staff assignments'),
                        if (shifts.isEmpty || offices.isEmpty)
                          const Text(
                              'Create an office and shift before assigning staff.'),
                        const SizedBox(height: 10),
                        TextField(
                            decoration: const InputDecoration(
                                hintText: 'Search staff',
                                prefixIcon: Icon(Icons.search)),
                            onChanged: (v) =>
                                setState(() => query = v.trim().toLowerCase())),
                        const SizedBox(height: 8),
                      ]);
                }
                final person = filtered[i - 1];
                final assigned =
                    person['office_id'] != null && person['shift_id'] != null;
                return ListTile(
                  title: Text(person['full_name'] ?? 'Staff member'),
                  subtitle: Text(assigned
                      ? '${names[person['office_id']]} · ${names[person['shift_id']]}\n${person['code']} · ${names[person['manager_id']] ?? "No manager"}${person['attendance_optional'] == true ? " · Optional" : ""}'
                      : '${person['role']} · Not assigned'),
                  trailing: const Icon(Icons.edit_outlined),
                  enabled: offices.isNotEmpty && shifts.isNotEmpty,
                  onTap: () => _edit('assign', data, person),
                );
              });
        });
  }
}

class _SetupDialog extends ConsumerStatefulWidget {
  final String action;
  final Json data;
  final Json? item;
  final String actorId;
  const _SetupDialog(this.action, this.data, this.item, this.actorId);
  @override
  ConsumerState<_SetupDialog> createState() => _SetupDialogState();
}

class _SetupDialogState extends ConsumerState<_SetupDialog> {
  final form = GlobalKey<FormState>();
  final values = <String, dynamic>{};
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    final p = widget.item;
    if (p == null) return;
    if (widget.action == 'office') {
      final rawOff = p['off_days'];
      final parsedOff = rawOff is List
          ? rawOff
              .map((e) => (e as num).toInt())
              .where((d) => d >= 1 && d <= 7)
              .toList()
          : <int>[];
      values.addAll({
        'id': p['id'],
        'name': p['name'],
        'address': p['address'],
        'lat': p['latitude'],
        'lng': p['longitude'],
        'radius': p['geofence_radius_meters'],
        'off_days': parsedOff,
      });
    } else if (widget.action == 'shift') {
      final shift = EmployeeShift.fromJson(p);
      values.addAll({
        'id': shift.id,
        'name': shift.name,
        'start': shift.startTime.substring(0, 5),
        'end': shift.endTime.substring(0, 5),
        'hours': shift.requiredHours,
        'grace': shift.gracePeriodMinutes,
        'flexible_start': shift.flexibleStart,
      });
    } else {
      for (final k in [
        'id',
        'office_id',
        'shift_id',
        'manager_id',
        'attendance_optional',
        'updated_at'
      ]) {
        values[k] = p[k];
      }
    }
  }

  Widget _option(String key, String label) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: values[key] == true,
        onChanged: (v) => setState(() => values[key] = v),
      );

  Widget _field(String key, String label,
          {String? initial, bool number = false}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextFormField(
              initialValue: values[key]?.toString() ?? initial,
              decoration: InputDecoration(labelText: label),
              keyboardType: number
                  ? const TextInputType.numberWithOptions(
                      signed: true, decimal: true)
                  : TextInputType.text,
              validator: (v) {
                final text = v?.trim() ?? '';
                if (text.isEmpty) return 'Required';
                if (number && double.tryParse(text)?.isFinite != true) {
                  return 'Enter a valid number';
                }
                if ((key == 'start' || key == 'end') &&
                    !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(text)) {
                  return 'Use HH:mm';
                }
                if ((key == 'grace' || key == 'radius') &&
                    int.tryParse(text) == null) {
                  return 'Use a whole number';
                }
                if (key == 'radius' &&
                    (int.parse(text) < 10 || int.parse(text) > 5000)) {
                  return 'Enter 10 to 5000 metres';
                }
                if (key == 'lat' && double.parse(text).abs() > 90) {
                  return 'Use -90 to 90';
                }
                if (key == 'lng' && double.parse(text).abs() > 180) {
                  return 'Use -180 to 180';
                }
                return null;
              },
              onSaved: (v) =>
                  values[key] = number ? num.parse(v!.trim()) : v!.trim()));
  Widget _select(String key, String title, List<Json> rows,
      {bool optional = false}) {
    final value = values[key];
    final has = rows.any((r) => r['id'] == value);
    return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          initialValue: has
              ? value
              : optional
                  ? ''
                  : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: title),
          items: [
            if (optional)
              const DropdownMenuItem(value: '', child: Text('No manager')),
            for (final r in rows)
              DropdownMenuItem<String>(
                  value: r['id'],
                  child: Text(r['name'] ?? r['full_name'] ?? 'Staff',
                      overflow: TextOverflow.ellipsis)),
          ],
          validator: (v) => !optional && v == null ? 'Required' : null,
          onChanged: (v) => values[key] = v == '' ? null : v,
          onSaved: (v) => values[key] = v == '' ? null : v,
        ));
  }

  Future<void> _save() async {
    if (busy || !form.currentState!.validate()) return;
    form.currentState!.save();
    setState(() => busy = true);
    try {
      if (ref.read(currentProfileProvider)?.id != widget.actorId) {
        throw StateError('Account changed. Reopen attendance setup.');
      }
      await ref
          .read(attendanceRepositoryProvider)
          .configure(widget.action, values);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = attendanceMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final creatingOffice = widget.action == 'office';
    final assigning = widget.action == 'assign';
    final editing = !assigning && widget.item != null;
    return PopScope(
        canPop: !busy,
        child: AlertDialog(
          scrollable: true,
          title: Text(assigning
              ? widget.item!['full_name'] ?? 'Assign employee'
              : editing
                  ? 'Edit ${widget.action}'
                  : creatingOffice
                      ? 'Add office'
                      : 'Add day shift'),
          content: SizedBox(
              width: 390,
              child: AbsorbPointer(
                  absorbing: busy,
                  child: Form(
                      key: form,
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (assigning) ...[
                              _select('office_id', 'Office',
                                  mapRows(widget.data['offices'])),
                              _select('shift_id', 'Shift',
                                  mapRows(widget.data['shifts'])),
                              _select(
                                  'manager_id',
                                  'Reporting manager',
                                  mapRows(widget.data['staff'])
                                      .where((e) =>
                                          e['id'] != widget.item!['id'] &&
                                          ['admin', 'manager']
                                              .contains(e['role']))
                                      .toList(),
                                  optional: true),
                              _option(
                                  'attendance_optional', 'Optional attendance'),
                            ] else ...[
                              if (editing) ...[
                                Text(
                                    'Close active shifts for affected staff before saving. Previous records keep their original details.',
                                    style: _muted(context)),
                                _gap,
                              ],
                              _field('name', 'Name'),
                              if (creatingOffice) ...[
                                _field('address', 'Address'),
                                _field('lat', 'Latitude', number: true),
                                _field('lng', 'Longitude', number: true),
                                _field('radius', 'Radius in metres',
                                    initial: '150', number: true),
                                const SizedBox(height: 4),
                                const Text(
                                  'Weekly off days (followed by teams using this office)',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final entry
                                        in OfficeLocation.dayLabels.entries)
                                      FilterChip(
                                        label: Text(entry.value),
                                        selected: ((values['off_days']
                                                    as List<int>?) ??
                                                const <int>[])
                                            .contains(entry.key),
                                        onSelected: (selected) {
                                          setState(() {
                                            final next = <int>[
                                              ...((values['off_days']
                                                      as List<int>?) ??
                                                  const <int>[])
                                            ];
                                            if (selected) {
                                              if (!next.contains(entry.key)) {
                                                next.add(entry.key);
                                              }
                                            } else {
                                              next.remove(entry.key);
                                            }
                                            next.sort();
                                            values['off_days'] = next;
                                          });
                                        },
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Check-in is still allowed on off days and will be counted as Overtime.',
                                  style: _muted(context, 11.5),
                                ),
                                const SizedBox(height: 8),
                              ] else ...[
                                _field('start', 'Start · HH:mm IST',
                                    initial: '09:00'),
                                _field(
                                    'end',
                                    values['flexible_start'] == true
                                        ? 'Latest scheduled end · HH:mm IST'
                                        : 'End · HH:mm IST',
                                    initial: '18:00'),
                                _field('hours', 'Required hours',
                                    initial: '8', number: true),
                                _field('grace', 'Grace in minutes',
                                    initial: '15', number: true),
                                _option('flexible_start',
                                    'Start at check-in and count required hours'),
                                const Text(
                                    'Only logged breaks reduce worked time. Less than half the required hours counts as a half day.'),
                              ],
                            ],
                            if (error != null)
                              Text(error!,
                                  style: TextStyle(
                                      color:
                                          Theme.of(context).colorScheme.error)),
                          ])))),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: busy ? null : _save,
                child: Text(busy
                    ? 'Saving…'
                    : editing
                        ? 'Save changes'
                        : 'Save'))
          ],
        ));
  }
}
