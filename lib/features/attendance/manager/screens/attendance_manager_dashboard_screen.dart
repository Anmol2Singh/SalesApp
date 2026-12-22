part of '../../widgets/attendance_workspace.dart';

class AttendanceManagerDashboardScreen extends ConsumerStatefulWidget {
  final AttendanceHome home;
  const AttendanceManagerDashboardScreen(this.home, {super.key});
  @override
  ConsumerState<AttendanceManagerDashboardScreen> createState() => _TeamState();
}

class _TeamState extends ConsumerState<AttendanceManagerDashboardScreen> {
  String search = '';
  bool reviewing = false;
  bool exporting = false;
  Future<void> _review(Json req, bool approve) async {
    if (reviewing) return;
    final text = approve ? 'Approve' : 'Reject';
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text('$text correction?'),
                content: Text(
                    '${req['name']} · ${req['date']}\n${approve ? 'The requested times will be recorded and hours recalculated.' : 'Recorded hours will stay unchanged.'}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(text))
                ]));
    if (!mounted || confirm != true) return;
    setState(() => reviewing = true);
    try {
      if (ref.read(currentProfileProvider)?.id != widget.home.employee.id) {
        throw StateError('Account changed. Reopen team attendance.');
      }
      await ref.read(attendanceRepositoryProvider).review(req['id'], approve);
      if (mounted) {
        _message(
            context, approve ? 'Correction approved.' : 'Correction rejected.');
      }
    } catch (e) {
      if (mounted) _message(context, attendanceMessage(e));
    } finally {
      if (mounted) {
        ref.invalidate(attendanceRequestsProvider);
        ref.invalidate(attendanceListProvider);
        setState(() => reviewing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(attendanceTeamDayProvider) ?? widget.home.day;
    final range = (from: day, to: day, team: true);
    final records = ref.watch(attendanceListProvider(range));
    final pending = ref.watch(attendanceRequestsProvider);
    return DefaultTabController(
        length: 2,
        child: Column(children: [
          const TabBar(
              tabs: [Tab(text: 'Daily records'), Tab(text: 'Corrections')]),
          Expanded(
              child: TabBarView(children: [
            Column(children: [
              Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(children: [
                    Row(children: [
                      Expanded(
                          child: OutlinedButton.icon(
                              icon: const Icon(Icons.date_range),
                              label: Text(_date(day)),
                              onPressed: () async {
                                final picked = await showDatePicker(
                                    context: context,
                                    firstDate: DateTime(2000),
                                    initialDate: day,
                                    lastDate: widget.home.day);
                                if (mounted && picked != null) {
                                  ref
                                      .read(attendanceTeamDayProvider.notifier)
                                      .state = picked;
                                }
                              })),
                      IconButton(
                          tooltip: 'Export daily PDF',
                          onPressed: exporting ||
                                  records.asData?.value.isNotEmpty != true
                              ? null
                              : () async {
                                  setState(() => exporting = true);
                                  try {
                                    await AttendancePdfReportService
                                        .previewTeam(
                                            context, day, records.requireValue);
                                  } catch (_) {
                                    if (context.mounted) {
                                      _message(context,
                                          'Could not export this report.');
                                    }
                                  } finally {
                                    if (mounted) {
                                      setState(() => exporting = false);
                                    }
                                  }
                                },
                          icon: const Icon(Icons.picture_as_pdf_outlined))
                    ]),
                    const SizedBox(height: 10),
                    TextField(
                        onChanged: (v) =>
                            setState(() => search = v.toLowerCase().trim()),
                        decoration: const InputDecoration(
                            hintText: 'Search employee or code',
                            prefixIcon: Icon(Icons.search))),
                  ])),
              Expanded(
                  child: records.when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (e, _) => _Notice(attendanceMessage(e),
                          retry: () =>
                              ref.invalidate(attendanceListProvider(range))),
                      data: (rows) {
                        final filtered = rows
                            .where((r) => '${r.employeeName} ${r.employeeCode}'
                                .toLowerCase()
                                .contains(search))
                            .toList();
                        if (filtered.isEmpty) {
                          return const _Notice(
                              'No matching attendance records.');
                        }
                        return ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: filtered.length + 1,
                            itemBuilder: (context, i) => i == 0
                                ? _title(
                                    '${filtered.length} recorded  ·  ${filtered.where((r) => r.isLate).length} late')
                                : _Entry(filtered[i - 1], team: true));
                      })),
            ]),
            pending.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => _Notice(attendanceMessage(e),
                    retry: () => ref.invalidate(attendanceRequestsProvider)),
                data: (items) => items.isEmpty
                    ? const _Notice('No requests awaiting your review.')
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final r = items[index];
                          String time(String key) =>
                              _clock(DateTime.tryParse(r[key] ?? ''));
                          return _Panel([
                            _title('${r['name']} · ${r['date']}'),
                            Text(
                                'Recorded: ${time('original_start')} – ${time('original_end')}'),
                            Text(
                                'Requested: ${time('start')} – ${time('end')} IST'),
                            const SizedBox(height: 8),
                            Text(r['reason']),
                            const SizedBox(height: 14),
                            Wrap(spacing: 12, children: [
                              OutlinedButton(
                                  onPressed: reviewing
                                      ? null
                                      : () => _review(r, false),
                                  child: const Text('Reject')),
                              FilledButton(
                                  onPressed:
                                      reviewing ? null : () => _review(r, true),
                                  child: const Text('Approve')),
                            ])
                          ]);
                        })),
          ])),
        ]));
  }
}
