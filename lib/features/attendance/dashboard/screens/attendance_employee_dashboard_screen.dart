part of '../../widgets/attendance_workspace.dart';

class AttendanceEmployeeDashboardScreen extends ConsumerWidget {
  final AttendanceHome home;
  final Future<void> Function() onRefresh;
  const AttendanceEmployeeDashboardScreen(this.home,
      {super.key, required this.onRefresh});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = home.day;
    final range = attendanceMonthRange(day);
    final month = ref.watch(attendanceListProvider(range));
    final name = home.employee.fullName.trim();
    final hour = officeTime(home.estimatedNow).hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
            ? 'Good afternoon'
            : 'Good evening';
    final c = Theme.of(context).colorScheme;

    final date = DateFormat('EEEE, d MMMM yyyy').format(day);
    Widget link(IconData icon, String title, String path) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: c.primary),
        title: Text(title, style: _type(15, weight: FontWeight.w600)),
        trailing: const Icon(LucideIcons.chevronRight, size: 18),
        onTap: () => context.push(path));
    return RefreshIndicator(
        onRefresh: () => refreshWithFeedback(context, onRefresh),
        child: _Page(
            header: LayoutBuilder(builder: (context, bounds) {
              final small = bounds.maxWidth < 640 ||
                  MediaQuery.textScalerOf(context).scale(14) > 17;
              return Row(children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(
                          '$greeting${name.isEmpty ? "" : ", ${name.split(' ').first}"}',
                          style:
                              _type(small ? 24 : 30, weight: FontWeight.w700)),
                      const SizedBox(height: 5),
                      Text(
                          '${small ? "" : "$name   ·   "}${home.employee.employeeCode}   ·   ${home.employee.attendanceRole.displayName}',
                          style: _muted(context, 14))
                    ])),
                if (!small) ...[
                  Icon(LucideIcons.calendarDays,
                      color: c.onSurfaceVariant, size: 18),
                  const SizedBox(width: 9),
                  Text(date, style: _type(14))
                ],
              ]);
            }),
            main: [
              _TodayCard(home),
              if (home.isTeamLeader) _LeaderTeamPunchSection(home),
              if (home.team)
                _Surface(
                    Column(children: [
                      link(LucideIcons.usersRound, 'Team attendance',
                          AppRoutes.attendanceManager),
                      if (home.admin) ...[
                        Divider(height: 1, color: c.outlineVariant),
                        link(LucideIcons.settings2, 'Attendance setup',
                            AppRoutes.attendanceAdmin)
                      ]
                    ]),
                    padding: 12),
              if (!home.ready)
                _Surface(Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title('Office and shift required'),
                      Text(home.admin
                          ? 'Open setup to create an office and assign a shift.'
                          : 'Ask your administrator to assign your office and shift.')
                    ])),
              _Surface(
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _heading(context, 'This month',
                            trailing: Text(DateFormat('MMM yyyy').format(day),
                                style: _muted(context))),
                        _gap,
                        month.when(
                            loading: () => const LinearProgressIndicator(),
                            error: (e, _) => _Notice(attendanceMessage(e),
                                retry: () => ref
                                    .invalidate(attendanceListProvider(range))),
                            data: (rows) => Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _Summary(summarize(rows, day),
                                          compact: true),
                                      _gap,
                                      Divider(
                                          height: 1, color: c.outlineVariant),
                                      if (rows.isEmpty)
                                        const _NoEntries()
                                      else ...[
                                        _gap,
                                        _heading(context, 'Recent activity'),
                                        for (final r in rows.take(3)) _Entry(r)
                                      ],
                                    ])),
                        Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                                style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero),
                                onPressed: () => context
                                    .replace(AppRoutes.attendanceReports),
                                iconAlignment: IconAlignment.end,
                                icon: const Icon(LucideIcons.arrowRight,
                                    size: 16),
                                label: const Text('View monthly report')))
                      ]),
                  padding: 20),
              if (home.requests.isNotEmpty)
                _Surface(Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _heading(context, 'My correction requests'),
                      for (final item in home.requests)
                        ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(item['requested_date']),
                            subtitle: Text(item['reason'] ?? ''),
                            trailing: _badge(context, item['status']))
                    ]))
            ],
            side: [
              if (home.ready) _ShiftDetails(home),
              if (month.asData != null) _Calendar(home, day, month.requireValue)
            ]));
  }
}

class _TodayCard extends StatelessWidget {
  final AttendanceHome h;
  const _TodayCard(this.h);
  @override
  Widget build(BuildContext context) {
    final local = officeTime(h.estimatedNow);
    final dark = local.hour >= 18 || local.hour < 6;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final color = h.onBreak
        ? const Color(0xffffbc6d)
        : h.working || h.record?.isCompleted == true
            ? const Color(0xff73ecd5)
            : const Color(0xffffda88);
    return Material(
        color: const Color(0xff302973),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CustomPaint(
              painter: _Skyline(dark),
              child: Padding(
                  padding: EdgeInsets.all(compact ? 19 : 26),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                color: Colors.white.withValues(alpha: .13),
                                border: Border.all(color: Colors.white24)),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.circle, size: 8, color: color),
                              const SizedBox(width: 8),
                              Flexible(
                                  child: Text(_status(h),
                                      style: _type(13,
                                          color: Colors.white,
                                          weight: FontWeight.w600)))
                            ])),
                        const SizedBox(height: 13),
                        _LiveTime((context) {
                          final time = officeTime(h.estimatedNow);
                          return FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Text(DateFormat('h:mm').format(time),
                                        style: _type(compact ? 42 : 52,
                                                color: Colors.white,
                                                weight: FontWeight.w700)
                                            .copyWith(letterSpacing: -1.6)),
                                    const SizedBox(width: 8),
                                    Text(DateFormat('a').format(time),
                                        style: _type(20,
                                            color: Colors.white,
                                            weight: FontWeight.w600)),
                                    const SizedBox(width: 8),
                                    Text('IST',
                                        style: _type(13,
                                            color: const Color(0xffdddffc)))
                                  ]));
                        }),
                        Text(_date(h.record?.attendanceDate ?? h.day),
                            style: _type(14, color: const Color(0xffe6e5ff))),
                        if (h.ready || h.isTeamLeader) ...[
                          const SizedBox(height: 22),
                          FilledButton.icon(
                              onPressed: () =>
                                  context.replace(AppRoutes.attendanceCheckIn),
                              style: FilledButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: const Color(0xff393292),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 18, vertical: 12)),
                              iconAlignment: IconAlignment.end,
                              icon:
                                  const Icon(LucideIcons.arrowRight, size: 18),
                              label: Text(h.isTeamLeader
                                  ? 'Team check-in'
                                  : h.isManagedByLeader
                                      ? 'View status'
                                      : h.working
                                          ? 'Manage shift'
                                          : h.record == null
                                              ? (h.isOffDay
                                                  ? 'Check in (Overtime)'
                                                  : 'Go to check-in')
                                              : 'View shift'))
                        ],
                      ]))),
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
              child: _LiveTime((_) => _Facts(h, onColor: true))),
          if (h.targetCheckout != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text('Target checkout · ${_clock(h.targetCheckout)} IST',
                    textAlign: TextAlign.center,
                    style: _type(14, color: Colors.white))),
        ]));
  }
}
