part of 'attendance_workspace.dart';

class _Calendar extends StatelessWidget {
  const _Calendar(this.home, this.month, this.rows);
  final AttendanceHome home;
  final DateTime month;
  final List<AttendanceRecord> rows;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final start = DateTime(month.year, month.month);
    final count = DateTime(month.year, month.month + 1, 0).day;
    final offset = start.weekday - 1;
    final byDay = {for (final row in rows) dayKey(row.attendanceDate): row};
    final off = home.shift?.sundayOff == true;
    final selected = home.day;
    final colors = [_green, _orange, c.primary];
    Widget cell(int index) {
      final number = index - offset + 1;
      if (number < 1 || number > count) return const SizedBox.shrink();
      final day = DateTime(start.year, start.month, number);
      final today = dayKey(day) == dayKey(selected);
      final row = byDay[dayKey(day)];
      final before = day.isBefore(home.employee.joiningDate);
      final rest =
          off && day.weekday == DateTime.sunday && !before && row == null;
      final future = day.isAfter(selected);
      final label = row?.statusLabel ??
          (before
              ? 'Before attendance started'
              : rest
                  ? 'Sunday off'
                  : future
                      ? 'Upcoming'
                      : today
                          ? 'Not checked in'
                          : 'No entry');
      final special = row != null &&
          (row.isLate ||
              row.isEarlyDeparture ||
              row.status != AttendanceRecordStatus.present);
      final marker = row == null
          ? null
          : special
              ? colors[1]
              : colors[0];
      void showDay() => showModalBottomSheet<void>(
          context: context,
          useSafeArea: true,
          builder: (ctx) => SafeArea(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(22),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _heading(ctx, _date(day),
                        trailing: IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(LucideIcons.x, size: 18))),
                    if (row != null)
                      _Entry(row)
                    else
                      Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(label)),
                  ]))));
      return Center(
          child: Semantics(
              label: '${_date(day)}, $label',
              button: true,
              child: InkWell(
                  onTap: showDay,
                  borderRadius: BorderRadius.circular(11),
                  child: Container(
                      width: 46,
                      height: 44,
                      alignment: Alignment.center,
                      child: Stack(alignment: Alignment.center, children: [
                        Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                color: today
                                    ? c.primary
                                    : rest
                                        ? c.primaryContainer
                                        : null),
                            child: Text('$number',
                                style: _type(13,
                                    color: today
                                        ? c.onPrimary
                                        : rest
                                            ? c.primary
                                            : future || before
                                                ? c.onSurfaceVariant
                                                : c.onSurface,
                                    weight: today || row != null
                                        ? FontWeight.w700
                                        : FontWeight.w500))),
                        if (marker != null)
                          Positioned(
                              bottom: 3,
                              child: Icon(Icons.circle,
                                  size: 5, color: today ? c.onPrimary : marker))
                      ])))));
    }

    Widget legend(Color shade, String name) =>
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.circle, size: 8, color: shade),
          const SizedBox(width: 6),
          Text(name, style: _muted(context, 12))
        ]);
    return _Surface(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _heading(context, DateFormat('MMMM yyyy').format(start),
              trailing:
                  Icon(LucideIcons.calendarDays, size: 20, color: c.primary)),
          _gap,
          Table(children: [
            TableRow(children: [
              for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(d,
                        textAlign: TextAlign.center,
                        style: _muted(context, 12)))
            ]),
            for (int i = 0; i < count + offset; i += 7)
              TableRow(children: [for (int j = 0; j < 7; j++) cell(i + j)])
          ]),
          const SizedBox(height: 14),
          Divider(height: 1, color: c.outlineVariant),
          const SizedBox(height: 14),
          Wrap(spacing: 16, runSpacing: 8, children: [
            legend(_green, 'Present'),
            legend(_orange, 'Other status'),
            if (off) legend(c.primary, 'Sunday off')
          ])
        ]),
        padding: 20);
  }
}

class _NoEntries extends StatelessWidget {
  const _NoEntries({this.full = false});
  final bool full;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final illustration = SizedBox(
        width: full ? 100 : 54,
        height: full ? 94 : 53,
        child: Stack(alignment: Alignment.center, children: [
          Transform.rotate(
              angle: -.16,
              child: Container(
                  width: full ? 66 : 35,
                  height: full ? 74 : 41,
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      color: c.primary.withValues(alpha: .11)))),
          Icon(LucideIcons.fileText, size: full ? 52 : 28, color: c.primary),
          Positioned(
              bottom: full ? 5 : 0,
              right: full ? 7 : 0,
              child: CircleAvatar(
                  radius: full ? 17 : 11,
                  backgroundColor: c.primary,
                  child: Icon(LucideIcons.clock3,
                      size: full ? 22 : 14, color: c.onPrimary)))
        ]));
    final text = Column(
        crossAxisAlignment:
            full ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Text('No entries this month',
              style: _type(full ? 18 : 15, weight: FontWeight.w600),
              textAlign: full ? TextAlign.center : TextAlign.start),
          const SizedBox(height: 5),
          Text('Recorded shifts will appear here.',
              style: _muted(context),
              textAlign: full ? TextAlign.center : TextAlign.start)
        ]);
    return Padding(
        padding: EdgeInsets.only(top: full ? 40 : 16, bottom: full ? 52 : 6),
        child: full
            ? Column(children: [illustration, _gap, text])
            : Row(children: [
                illustration,
                const SizedBox(width: 16),
                Expanded(child: text)
              ]));
  }
}
