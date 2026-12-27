part of '../../widgets/attendance_workspace.dart';

class AttendanceEmployeeReportScreen extends ConsumerStatefulWidget {
  final AttendanceHome home;
  const AttendanceEmployeeReportScreen(this.home, {super.key});
  @override
  ConsumerState<AttendanceEmployeeReportScreen> createState() => _ReportState();
}

class _ReportState extends ConsumerState<AttendanceEmployeeReportScreen> {
  bool exporting = false;
  @override
  Widget build(BuildContext context) {
    final day = widget.home.day;
    final range =
        attendanceMonthRange(day, ref.watch(attendanceReportMonthProvider));
    final month = range.from;
    void changeMonth(int offset) =>
        ref.read(attendanceReportMonthProvider.notifier).state =
            DateTime(month.year, month.month + offset);
    final records = ref.watch(attendanceListProvider(range));
    final data = records.asData?.value;
    final c = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final picker = Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
          tooltip: 'Previous month',
          onPressed: () => changeMonth(-1),
          icon: const Icon(LucideIcons.chevronLeft, size: 19)),
      Flexible(
          child: Text(DateFormat('MMMM yyyy').format(month),
              textAlign: TextAlign.center,
              style: _type(18, weight: FontWeight.w700))),
      IconButton(
          tooltip: 'Next month',
          onPressed: range.to.isBefore(day) ? () => changeMonth(1) : null,
          icon: const Icon(LucideIcons.chevronRight, size: 19))
    ]);
    final actions = Wrap(spacing: 12, runSpacing: 8, children: [
      OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: EdgeInsets.symmetric(horizontal: wide ? 14 : 10)),
          onPressed: data == null || data.isEmpty || exporting
              ? null
              : () async {
                  setState(() => exporting = true);
                  try {
                    await AttendancePdfReportService.generateAndPreviewPdf(
                        context,
                        employee: widget.home.employee,
                        records: data,
                        periodStart: month,
                        periodEnd: range.to);
                  } catch (_) {
                    if (context.mounted) {
                      _message(
                          context, 'Could not create the report. Try again.');
                    }
                  } finally {
                    if (mounted) setState(() => exporting = false);
                  }
                },
          icon: const Icon(LucideIcons.download, size: 16),
          label: Text(exporting ? 'Preparing…' : 'Export PDF')),
      if (widget.home.ready)
        FilledButton.icon(
            style: FilledButton.styleFrom(
                padding: EdgeInsets.symmetric(horizontal: wide ? 18 : 10)),
            icon: const Icon(LucideIcons.filePenLine, size: 17),
            onPressed: () async {
              final submitted = await showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => _CorrectionDialog(widget.home, range.to));
              if (submitted == true && context.mounted) {
                _message(context, 'Correction sent for review.');
                ref.invalidate(attendanceHomeProvider);
              }
            },
            label: const Text('Request correction')),
    ]);
    return _Page(
        sideFirstOnMobile: true,
        header:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (wide)
                  Text('My reports', style: _type(28, weight: FontWeight.w700))
                else
                  picker,
                actions,
              ]),
          _gap,
          if (widget.home.admin) const AdminAttendanceReportCard(),
          _Surface(
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (wide) ...[picker, _gap],
            if (data != null)
              _Summary(summarize(data, day))
            else if (records.isLoading)
              const LinearProgressIndicator()
            else
              Text('Monthly summary unavailable', style: _muted(context))
          ]))
        ]),
        main: [
          _Surface(
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _heading(context, 'Daily records',
                trailing: _badge(context, 'IST')),
            const SizedBox(height: 14),
            Divider(height: 1, color: c.outlineVariant),
            records.when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => _Notice(attendanceMessage(e),
                    retry: () => ref.invalidate(attendanceListProvider(range))),
                data: (rows) => rows.isEmpty
                    ? const _NoEntries(full: true)
                    : Column(children: [
                        for (final (i, row) in rows.indexed) ...[
                          if (i > 0)
                            Divider(height: 1, color: c.outlineVariant),
                          _Entry(row)
                        ]
                      ]))
          ]))
        ],
        side: [
          if (data != null) _Calendar(widget.home, month, data)
        ]);
  }
}

class _CorrectionDialog extends ConsumerStatefulWidget {
  final AttendanceHome home;
  final DateTime initial;
  const _CorrectionDialog(this.home, this.initial);
  @override
  ConsumerState<_CorrectionDialog> createState() => _CorrectionState();
}

class _CorrectionState extends ConsumerState<_CorrectionDialog> {
  late DateTime date = widget.initial.isBefore(widget.home.employee.joiningDate)
      ? widget.home.day
      : widget.initial;
  TimeOfDay? start, end;
  String reason = '';
  bool busy = false;
  String? error;
  Future<void> _save() async {
    if (busy) return;
    if (start == null ||
        end == null ||
        _sqlTime(start!).compareTo(_sqlTime(end!)) >= 0 ||
        reason.trim().length < 3) {
      setState(() => error = 'Choose valid times and enter a reason.');
      return;
    }
    setState(() => busy = true);
    try {
      if (ref.read(currentProfileProvider)?.id != widget.home.employee.id) {
        throw StateError('Account changed. Reopen your report.');
      }
      await ref
          .read(attendanceRepositoryProvider)
          .request(date, _sqlTime(start!), _sqlTime(end!), reason.trim());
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
    Widget time(bool first) {
      final selected = first ? start : end;
      return OutlinedButton(
          onPressed: () async {
            final picked = await showTimePicker(
                context: context,
                initialTime:
                    selected ?? TimeOfDay(hour: first ? 9 : 18, minute: 0));
            if (mounted && picked != null) {
              setState(() {
                if (first) {
                  start = picked;
                } else {
                  end = picked;
                }
              });
            }
          },
          child: Text(
              '${first ? 'In' : 'Out'} · ${selected?.format(context) ?? "Select"}'));
    }

    return PopScope(
        canPop: !busy,
        child: AlertDialog(
            scrollable: true,
            title: const Text('Correct attendance'),
            content: AbsorbPointer(
                absorbing: busy,
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                          'Enter completed shift times in IST. Logged breaks are preserved.'),
                      TextButton(
                          onPressed: () async {
                            final day = await showDatePicker(
                                context: context,
                                initialDate: date,
                                firstDate: widget.home.employee.joiningDate,
                                lastDate: widget.home.day);
                            if (mounted && day != null) {
                              setState(() => date = day);
                            }
                          },
                          child: Text(_date(date))),
                      time(true),
                      time(false),
                      TextField(
                          decoration:
                              const InputDecoration(labelText: 'Reason'),
                          onChanged: (value) => reason = value,
                          maxLines: 2,
                          maxLength: 500),
                      if (error != null)
                        Text(error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                    ])),
            actions: [
              TextButton(
                  onPressed: busy ? null : () => Navigator.pop(context),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: busy ? null : _save,
                  child: Text(busy ? 'Sending…' : 'Send request'))
            ]));
  }
}
