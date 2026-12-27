part of '../../widgets/attendance_workspace.dart';

class _LiveTime extends StatefulWidget {
  const _LiveTime(this.builder, {this.seconds = false});
  final WidgetBuilder builder;
  final bool seconds;
  @override
  State<_LiveTime> createState() => _LiveTimeState();
}

class _LiveTimeState extends State<_LiveTime> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(Duration(seconds: widget.seconds ? 1 : 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

class AttendanceCheckInScreen extends ConsumerWidget {
  final AttendanceHome home;
  const AttendanceCheckInScreen(this.home, {super.key});
  Future<void> _submit(
      BuildContext context, WidgetRef ref, String event) async {
    if (ref.read(attendanceBusyProvider) || !home.ready) return;
    final repo = ref.read(attendanceRepositoryProvider);
    final state = ref.read(attendanceBusyProvider.notifier);
    state.state = true;
    bool sent = false;
    try {
      final position = await ref
          .read(attendanceLocationProvider)()
          .timeout(const Duration(seconds: 30));
      if (!context.mounted) return;
      final issue = AttendanceLocationService.validate(
        position,
        home.office?.geofenceRadiusMeters ?? 150,
        allowAnywhere: home.allowAnywhere,
      );
      if (issue != null) throw StateError(issue);
      if (ref.read(currentProfileProvider)?.id != home.employee.id ||
          ref.read(attendanceHomeProvider).valueOrNull != home) {
        throw StateError('Attendance changed. Refresh before submitting.');
      }
      sent = true;
      await repo.punch(event, home.record?.id, position.latitude!,
          position.longitude!, position.accuracy!);
      if (context.mounted) {
        _message(
            context,
            switch (event) {
              'check_in' => 'Checked in successfully.',
              'check_out' => 'Checked out successfully.',
              'break_start' => 'Break started.',
              _ => 'Break ended.',
            });
      }
    } catch (e) {
      if (context.mounted) _message(context, attendanceMessage(e));
    } finally {
      if (state.mounted) state.state = false;
      if (sent && context.mounted) refreshAttendance(ref);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(attendanceBusyProvider);
    Widget action(String event, String label, IconData icon) =>
        FilledButton.icon(
            onPressed: busy ? null : () => _submit(context, ref, event),
            icon: Icon(icon),
            label: Text(label));
    final c = Theme.of(context).colorScheme;
    final controls = <Widget>[
      if (home.isManagedByLeader)
        _LeaderManagedNotice(
          leaderName: home.teamLeaderName ?? 'Team Leader',
          teamName: home.managedTeamName ?? 'your team',
        )
      else if (home.ready && (home.working || home.record == null)) ...[
        if (busy)
          const LinearProgressIndicator(
              semanticsLabel: 'Checking location and confirming attendance'),
        if (home.opensAt?.isAfter(home.estimatedNow) == true)
          Text('Check-in opens at ${_clock(home.opensAt)} IST',
              textAlign: TextAlign.center)
        else if (!home.working)
          action('check_in', 'Check in', LucideIcons.logIn)
        else if (home.onBreak)
          action('break_end', 'End break', LucideIcons.play)
        else ...[
          action('break_start', 'Start break', LucideIcons.coffee),
          const SizedBox(height: 10),
          OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      final ok = await showDialog<bool>(
                          context: context,
                          builder: (d) => AlertDialog(
                                  title: const Text('Finish this shift?'),
                                  content: Text(home.targetCheckout
                                              ?.isAfter(home.estimatedNow) ==
                                          true
                                      ? 'You have not completed your required hours. Checking out now will be marked Early. You can check in once per day.'
                                      : 'You can check in once per day.'),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(d, false),
                                        child: const Text('Cancel')),
                                    FilledButton(
                                        onPressed: () => Navigator.pop(d, true),
                                        child: const Text('Confirm checkout'))
                                  ]));
                      if (ok == true && context.mounted) {
                        await _submit(context, ref, 'check_out');
                      }
                    },
              icon: const Icon(LucideIcons.logOut),
              label: const Text('Check out')),
        ],
      ],
    ];
    return _Page(
        header: MediaQuery.sizeOf(context).width >= 900
            ? Text('Time clock', style: _type(28, weight: FontWeight.w700))
            : null,
        main: [
          _Surface(
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 10,
                children: [
                  Text(_date(home.record?.attendanceDate ?? home.day),
                      style: _type(15, weight: FontWeight.w600)),
                  _badge(context, _status(home),
                      color: home.onBreak
                          ? _orange
                          : home.working
                              ? _green
                              : null)
                ]),
            _gap,
            _LiveTime((context) {
              final now = home.estimatedNow;
              final worked = home.workedMinutes(now);
              final required = home.shift?.requiredMinutes ?? 0;
              final local = officeTime(now);
              return Column(children: [
                LayoutBuilder(builder: (context, b) {
                  final diameter = math.min(b.maxWidth,
                      MediaQuery.sizeOf(context).height < 750 ? 202.0 : 244.0);
                  return CustomPaint(
                      painter: _Dial(
                          home.onBreak ? _orange : c.primary,
                          c.primaryContainer,
                          required > 0
                              ? (worked / required).clamp(0.0, 1.0)
                              : 0),
                      child: SizedBox.square(
                          dimension: diameter,
                          child: Center(
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 34),
                                      child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text('IST', style: _muted(context)),
                                            const SizedBox(height: 4),
                                            Text(
                                                DateFormat('h:mm:ss')
                                                    .format(local),
                                                style: _type(33,
                                                        weight: FontWeight.w700)
                                                    .copyWith(
                                                        fontFeatures: const [
                                                      FontFeature
                                                          .tabularFigures()
                                                    ])),
                                            Text(DateFormat('a').format(local),
                                                style: _type(15,
                                                    color: c.primary,
                                                    weight: FontWeight.w700)),
                                          ]))))));
                }),
                _gap,
                _Facts(home),
              ]);
            }, seconds: true),
            if (home.targetCheckout != null) ...[
              _gap,
              Text(
                  'Target checkout · ${DateFormat('h:mm:ss a').format(officeTime(home.targetCheckout!))} IST',
                  style: _type(14, color: c.primary, weight: FontWeight.w600),
                  textAlign: TextAlign.center)
            ],
            if (home.onBreak) ...[
              _gap,
              Text('Target checkout will update when you end your break.',
                  style: _muted(context), textAlign: TextAlign.center)
            ],
            if (home.record?.isLate == true ||
                home.record?.isCompleted == true) ...[
              _gap,
              Center(
                  child: _badge(context, home.record!.statusLabel,
                      color:
                          home.record!.isEarlyDeparture || home.record!.isLate
                              ? _orange
                              : _green))
            ],
            if (home.isManagedByLeader) ...[
              _gap,
              _LeaderManagedNotice(
                leaderName: home.teamLeaderName ?? 'Team Leader',
                teamName: home.managedTeamName ?? 'your team',
              ),
            ] else if (!home.ready)
              const _Notice(
                  'An administrator must assign an office and shift first.')
            else if (!home.working && home.record != null) ...[
              _gap,
              TextButton.icon(
                  onPressed: () => context.replace(AppRoutes.attendanceReports),
                  icon: const Icon(LucideIcons.fileText, size: 17),
                  label: const Text('View report or request a correction'))
            ] else ...[
              if (home.isOffDay) ...[
                _gap,
                _badge(context, 'Weekly off · All hours count as Overtime',
                    color: _blue),
              ],
              _gap,
              if (!home.working) ...[
                Text(
                    home.allowAnywhere
                        ? 'Check-in anywhere enabled (GPS location will be captured).'
                        : 'Stay within ${home.office!.geofenceRadiusMeters} m of ${home.office!.name}.',
                    style: _muted(context),
                    textAlign: TextAlign.center),
                const SizedBox(height: 10)
              ],
              ...controls
            ],
          ])),
          if (home.isTeamLeader) ...[
            _gap,
            _LeaderTeamPunchSection(home),
          ],
        ],
        side: home.ready && home.office != null
            ? [
                _OfficeCard(home),
                _ShiftDetails(home, showOffice: false),
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                        home.shift!.flexibleStart
                            ? 'Later arrivals are marked Late. Leaving before you complete your required hours is marked Early. Only logged breaks are deducted.'
                            : 'Only logged breaks are deducted.',
                        style: _muted(context)))
              ]
            : []);
  }
}

class _LeaderManagedNotice extends StatelessWidget {
  final String leaderName;
  final String teamName;
  const _LeaderManagedNotice(
      {required this.leaderName, required this.teamName});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(LucideIcons.shieldAlert,
              size: 19, color: Color(0xFFB45309)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Managed by Team Leader',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Only your team leader ($leaderName) can check in and check out members of $teamName.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: c.onSurface.withValues(alpha: 0.8),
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

class _LeaderTeamPunchSection extends ConsumerStatefulWidget {
  final AttendanceHome home;
  const _LeaderTeamPunchSection(this.home);

  @override
  ConsumerState<_LeaderTeamPunchSection> createState() =>
      _LeaderTeamPunchSectionState();
}

class _LeaderTeamPunchSectionState
    extends ConsumerState<_LeaderTeamPunchSection> {
  String? _busyMemberId;

  Future<void> _punchMember({
    required Json member,
    required String event,
  }) async {
    if (ref.read(attendanceBusyProvider) || _busyMemberId != null) return;
    final memberId = member['employee_id']?.toString();
    final memberName = member['full_name']?.toString() ?? 'Member';
    if (memberId == null || memberId.isEmpty) return;

    final isSelf = memberId == widget.home.employee.id;
    final rawRec = member['record'];
    final recordId = rawRec is Map ? rawRec['id']?.toString() : null;
    final allowAnywhere = member['allow_anywhere'] == true;
    final radius = (member['office_radius'] as num?)?.toInt() ?? 150;

    if (event == 'check_out') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('Check out $memberName?'),
          content: const Text(
              'Confirm check-out for this team member. GPS location will be recorded.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Check out'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    final repo = ref.read(attendanceRepositoryProvider);
    final busyState = ref.read(attendanceBusyProvider.notifier);
    busyState.state = true;
    setState(() => _busyMemberId = memberId);
    bool sent = false;
    try {
      final position = await ref
          .read(attendanceLocationProvider)()
          .timeout(const Duration(seconds: 30));
      if (!mounted) return;
      final issue = AttendanceLocationService.validate(
        position,
        radius,
        allowAnywhere: allowAnywhere,
      );
      if (issue != null) throw StateError(issue);

      sent = true;
      await repo.punch(
        event,
        recordId,
        position.latitude!,
        position.longitude!,
        position.accuracy!,
        targetEmployeeId: isSelf ? null : memberId,
      );
      if (mounted) {
        _message(
          context,
          isSelf
              ? (event == 'check_in'
                  ? 'Checked in successfully.'
                  : 'Checked out successfully.')
              : (event == 'check_in'
                  ? '$memberName checked in successfully.'
                  : '$memberName checked out successfully.'),
        );
      }
    } catch (e) {
      if (mounted) _message(context, attendanceMessage(e));
    } finally {
      if (busyState.mounted) busyState.state = false;
      if (mounted) setState(() => _busyMemberId = null);
      if (sent && mounted) refreshAttendance(ref);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final globalBusy = ref.watch(attendanceBusyProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final team in widget.home.ledTeams) ...[
          _Surface(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.usersRound, size: 19, color: c.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Team Check-in · ${team['name'] ?? 'Team'}',
                        style: _type(16, weight: FontWeight.w700),
                      ),
                    ),
                    _badge(context, 'Leader', color: _orange),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Check in and check out each team member individually.',
                  style: _muted(context, 12.5),
                ),
                const SizedBox(height: 12),
                ...() {
                  final members = mapRows(team['members'] ?? []);
                  if (members.isEmpty) {
                    return <Widget>[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text('No members assigned to this team yet.',
                            style: _muted(context)),
                      ),
                    ];
                  }
                  return <Widget>[
                    for (final (idx, m) in members.indexed) ...[
                      if (idx > 0) Divider(height: 1, color: c.outlineVariant),
                      _buildMemberRow(context, m, globalBusy),
                    ],
                  ];
                }(),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildMemberRow(BuildContext context, Json m, bool globalBusy) {
    final c = Theme.of(context).colorScheme;
    final id = m['employee_id']?.toString() ?? '';
    final isSelf = id == widget.home.employee.id;
    final name = m['full_name']?.toString() ?? 'Member';
    final code = m['employee_code']?.toString() ?? '';
    final ready = m['ready'] == true;
    final rawRec = m['record'];
    final hasRec = rawRec is Map;
    final checkIn = hasRec
        ? DateTime.tryParse(rawRec['check_in_time']?.toString() ?? '')
        : null;
    final checkOut = hasRec
        ? DateTime.tryParse(rawRec['check_out_time']?.toString() ?? '')
        : null;
    final onBreak = hasRec &&
        rawRec['break_started_at'] != null &&
        rawRec['break_started_at'].toString().isNotEmpty;
    final working = checkIn != null && checkOut == null;
    final completed = checkIn != null && checkOut != null;
    final isBusy = _busyMemberId == id;

    final String statusText;
    final Color statusColor;
    if (!ready) {
      statusText = 'Setup pending';
      statusColor = _orange;
    } else if (completed) {
      final mins = (rawRec['total_working_minutes'] as num?)?.toInt() ?? 0;
      statusText = 'Done · ${_hours(mins)}';
      statusColor = _green;
    } else if (onBreak) {
      statusText = 'On break · In ${_clock(checkIn)}';
      statusColor = _orange;
    } else if (working) {
      statusText = 'In · ${_clock(checkIn)}';
      statusColor = _green;
    } else {
      statusText = 'Not checked in';
      statusColor = c.onSurfaceVariant;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSelf ? '$name (You)' : name,
                  style: _type(14, weight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${code.isNotEmpty ? '$code · ' : ''}$statusText',
                  style: _type(12, color: statusColor),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!ready)
            const SizedBox.shrink()
          else if (isBusy)
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (!hasRec)
            FilledButton.tonalIcon(
              onPressed: globalBusy
                  ? null
                  : () => _punchMember(member: m, event: 'check_in'),
              icon: const Icon(LucideIcons.logIn, size: 15),
              label: const Text('Check in'),
            )
          else if (working && !onBreak)
            OutlinedButton.icon(
              onPressed: globalBusy
                  ? null
                  : () => _punchMember(member: m, event: 'check_out'),
              icon: const Icon(LucideIcons.logOut, size: 15),
              label: const Text('Check out'),
            )
          else if (completed)
            _badge(context, 'Completed', color: _green),
        ],
      ),
    );
  }
}

class _OfficeCard extends StatelessWidget {
  const _OfficeCard(this.home);
  final AttendanceHome home;
  @override
  Widget build(BuildContext context) {
    final office = home.office!;
    final c = Theme.of(context).colorScheme;
    return _Surface(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
                color: c.primaryContainer,
                borderRadius: BorderRadius.circular(14)),
            child: Icon(LucideIcons.mapPin, color: c.primary, size: 23)),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Office location', style: _muted(context)),
          Text(office.name, style: _type(17, weight: FontWeight.w700))
        ])),
        IconButton(
            tooltip: 'Open office in Google Maps',
            onPressed: () async {
              try {
                if (await launchUrl(
                    Uri.https('www.google.com', '/maps/search/', {
                      'api': '1',
                      'query': '${office.latitude},${office.longitude}'
                    }),
                    mode: LaunchMode.externalApplication)) {
                  return;
                }
              } catch (_) {}
              if (context.mounted) {
                _message(context, 'Could not open Google Maps.');
              }
            },
            icon: Icon(LucideIcons.externalLink, color: c.primary, size: 19))
      ]),
      const SizedBox(height: 14),
      Text(office.address, style: _type(14)),
      const SizedBox(height: 12),
      _badge(context, '${office.geofenceRadiusMeters} m radius', color: _green),
      const SizedBox(height: 16),
      Divider(height: 1, color: c.outlineVariant),
      const SizedBox(height: 16),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(LucideIcons.shieldCheck, color: c.onSurfaceVariant, size: 17),
        const SizedBox(width: 8),
        Expanded(
            child: Text(
                'Location is recorded only when you check in, log a break or check out.',
                style: _muted(context)))
      ])
    ]));
  }
}
