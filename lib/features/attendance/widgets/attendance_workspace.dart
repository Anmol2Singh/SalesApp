import 'dart:async';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../auth/providers/auth_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/widgets/data_refresh_button.dart';
import '../check_in/services/attendance_location_service.dart';
import '../providers/attendance_providers.dart';
import '../repositories/attendance_repository.dart';
import '../models/attendance_record_model.dart';
import '../models/attendance_report_model.dart';
import '../models/office_location_model.dart';
import '../models/shift_model.dart';
import '../reports/services/attendance_pdf_report_service.dart';
import '../reports/widgets/admin_attendance_report_card.dart';
import '../admin/widgets/attendance_teams_and_reports_section.dart';
import 'attendance_bottom_nav.dart';

part 'attendance_layout.dart';
part 'attendance_art.dart';
part 'attendance_calendar.dart';
part '../dashboard/screens/attendance_employee_dashboard_screen.dart';
part '../check_in/screens/attendance_check_in_screen.dart';
part '../reports/screens/attendance_employee_report_screen.dart';
part '../manager/screens/attendance_manager_dashboard_screen.dart';
part '../admin/screens/attendance_admin_dashboard_screen.dart';

String _clock(DateTime? time) =>
    time == null ? '—' : DateFormat('h:mm a').format(officeTime(time));
String _hours(int minutes) =>
    '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, "0")}m';
String _date(DateTime day) => DateFormat('EEE, d MMM yyyy').format(day);
String _sqlTime(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
void _message(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(text),
    ));
}

class AttendanceWorkspace extends ConsumerStatefulWidget {
  final String path;
  const AttendanceWorkspace({super.key, required this.path});
  @override
  ConsumerState<AttendanceWorkspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends ConsumerState<AttendanceWorkspace>
    with WidgetsBindingObserver {
  Timer? _midnight;
  AttendanceHome? _scheduled;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        !ref.read(attendanceBusyProvider)) {
      refreshAttendance(ref);
    }
  }

  void _exit() {
    if (context.canPop()) {
      context.pop();
    } else {
      final profile = ref.read(currentProfileProvider);
      context.go(
          profile == null ? AppRoutes.login : getRoleHome(profile.primaryRole));
    }
  }

  Future<void> _reload() async {
    final lock = ref.read(attendanceBusyProvider.notifier);
    if (lock.state) return;
    final path = widget.path;
    final previous = ref.read(attendanceHomeProvider).valueOrNull;
    lock.state = true;
    try {
      final requests = <Future<void>>[
        ref.refresh(attendanceHomeProvider.future)
      ];
      if (previous != null) {
        final day = previous.day;
        if (path == AppRoutes.attendanceManager && previous.team) {
          final selected = ref.read(attendanceTeamDayProvider) ?? day;
          requests.add(ref.refresh(
              attendanceListProvider((from: selected, to: selected, team: true))
                  .future));
          requests.add(ref.refresh(attendanceRequestsProvider.future));
        } else if (path == AppRoutes.attendanceAdmin && previous.admin) {
          requests.add(ref.refresh(attendanceSetupProvider.future));
        } else if (path == AppRoutes.attendanceReports ||
            path == AppRoutes.attendanceDashboard) {
          final month = path == AppRoutes.attendanceReports
              ? ref.read(attendanceReportMonthProvider)
              : null;
          requests.add(ref.refresh(
              attendanceListProvider(attendanceMonthRange(day, month)).future));
        }
      }
      await Future.wait(requests);
    } finally {
      if (lock.mounted) lock.state = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final allowed = ref.watch(attendanceAllowedProvider);
    final busy = ref.watch(attendanceBusyProvider);
    final path = widget.path;
    final managing = path == AppRoutes.attendanceAdmin ||
        path == AppRoutes.attendanceManager;
    final profile = ref.watch(currentProfileProvider);
    final home = allowed ? ref.watch(attendanceHomeProvider) : null;
    final current = home?.asData?.value;
    if (_scheduled != current) {
      _scheduled = current;
      _midnight?.cancel();
      if (current != null) {
        final now = current.estimatedNow;
        final local = officeTime(now);
        final midnight =
            DateTime.utc(local.year, local.month, local.day + 1, 0, 0, 1);
        var delay = midnight.difference(local);
        final untilOpen = current.opensAt?.difference(now);
        if (untilOpen != null &&
            untilOpen > Duration.zero &&
            untilOpen < delay) {
          delay = untilOpen + const Duration(seconds: 1);
        }
        if (current.working) {
          final untilExpiry = current.record!.checkInTime!
              .add(const Duration(hours: 24, seconds: 1))
              .difference(now);
          if (untilExpiry > Duration.zero && untilExpiry < delay) {
            delay = untilExpiry;
          }
        }
        _midnight = Timer(delay, () {
          if (mounted && !ref.read(attendanceBusyProvider)) {
            refreshAttendance(ref);
          }
        });
      }
    }
    final heading = switch (path) {
      AppRoutes.attendanceAdmin => 'Attendance setup',
      AppRoutes.attendanceManager => 'Team attendance',
      AppRoutes.attendanceReports => 'My reports',
      AppRoutes.attendanceCheckIn => 'Time clock',
      _ => 'Attendance',
    };
    final tab = switch (path) {
      AppRoutes.attendanceCheckIn => AttendanceNavTab.attendance,
      AppRoutes.attendanceReports => AttendanceNavTab.report,
      _ => AttendanceNavTab.dashboard,
    };
    Widget content(AttendanceHome h) {
      if (h.employee.id != profile?.id ||
          (path == AppRoutes.attendanceAdmin && !h.admin) ||
          (path == AppRoutes.attendanceManager && !h.team)) {
        return const _Notice('This page is not available for your role.');
      }
      return KeyedSubtree(
          key: ValueKey('${h.employee.id}:$path'),
          child: switch (path) {
            AppRoutes.attendanceAdmin => AttendanceAdminDashboardScreen(h),
            AppRoutes.attendanceManager => AttendanceManagerDashboardScreen(h),
            AppRoutes.attendanceReports => AttendanceEmployeeReportScreen(h),
            AppRoutes.attendanceCheckIn => AttendanceCheckInScreen(h),
            _ => AttendanceEmployeeDashboardScreen(h, onRefresh: _reload),
          });
    }

    void switchTab(AttendanceNavTab next) {
      if (busy || next == tab || profile == null) return;
      if (next == AttendanceNavTab.more) {
        context.go(getRoleHome(profile.primaryRole));
        return;
      }
      context.replace(switch (next) {
        AttendanceNavTab.report => AppRoutes.attendanceReports,
        AttendanceNavTab.attendance => AppRoutes.attendanceCheckIn,
        _ => AppRoutes.attendanceDashboard,
      });
    }

    final width = MediaQuery.sizeOf(context).width;
    final wide =
        width >= 900 && MediaQuery.textScalerOf(context).scale(14) <= 17;
    final showNav = allowed && !managing;
    Widget nav() => AbsorbPointer(
        absorbing: busy,
        child: AttendanceBottomNav(
            activeTab: tab, horizontal: wide, onTabSelected: switchTab));
    return Theme(
        data: _attendanceTheme(context),
        child: Builder(builder: (ctx) {
          final title = wide && !managing ? 'Attendance' : heading;
          final header = _Header(
            title: title,
            wide: wide,
            name: current?.employee.fullName,
            back: busy ? null : _exit,
            showRefresh: allowed,
            refresh: busy || home?.isLoading == true ? null : _reload,
            navigation: wide && showNav ? nav() : null,
          );
          return PopScope(
              canPop: !busy,
              child: Scaffold(
                  body: Column(children: [
                    header,
                    Expanded(
                        child: SafeArea(
                            top: false,
                            child: Align(
                                alignment: Alignment.topCenter,
                                child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                        maxWidth: managing ? 1060 : 1248),
                                    child: home == null
                                        ? const _Notice(
                                            'Attendance access unavailable.')
                                        : home.when(
                                            skipLoadingOnRefresh: true,
                                            loading: () => const Center(
                                                child:
                                                    CircularProgressIndicator()),
                                            error: (e, _) => _Notice(
                                                attendanceMessage(e),
                                                retry: () =>
                                                    refreshAttendance(ref)),
                                            data: content))))),
                  ]),
                  bottomNavigationBar: showNav && !wide ? nav() : null));
        }));
  }
}

class _Header extends StatelessWidget {
  const _Header(
      {required this.title,
      required this.wide,
      required this.name,
      required this.back,
      required this.showRefresh,
      required this.refresh,
      required this.navigation});
  final String title;
  final bool wide, showRefresh;
  final String? name;
  final VoidCallback? back;
  final Future<void> Function()? refresh;
  final Widget? navigation;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final initials = name
        ?.trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s.characters.first.toUpperCase())
        .join();
    final row = Row(children: [
      IconButton(
          tooltip: 'Back',
          icon: const Icon(LucideIcons.arrowLeft, size: 21),
          onPressed: back),
      if (wide) ...[
        const SizedBox(width: 10),
        DecoratedBox(
            decoration: BoxDecoration(
                color: c.primary, borderRadius: BorderRadius.circular(11)),
            child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(LucideIcons.clock4, color: c.onPrimary, size: 21))),
        const SizedBox(width: 11)
      ],
      Expanded(
          child: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _type(19, weight: FontWeight.w700))),
      if (navigation != null) navigation!,
      if (navigation != null) const Spacer(),
      if (showRefresh)
        DataRefreshButton(
            tooltip: 'Refresh attendance',
            onPressed: refresh,
            icon: const Icon(LucideIcons.refreshCw, size: 18)),
      if (initials != null) ...[
        SizedBox(width: wide ? 12 : 4),
        Tooltip(
            message: name!,
            child: CircleAvatar(
                radius: wide ? 19 : 16,
                backgroundColor: c.primaryContainer,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(initials,
                        style: _type(13,
                            color: c.primary, weight: FontWeight.w700))))),
        const SizedBox(width: 8)
      ],
    ]);
    return Material(
        color: c.surface,
        child: SafeArea(
            bottom: false,
            child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    border:
                        Border(bottom: BorderSide(color: c.outlineVariant))),
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1248),
                    child: SizedBox(
                        height: wide ? 74 : 60,
                        child: Padding(
                            padding:
                                EdgeInsets.symmetric(horizontal: wide ? 18 : 6),
                            child: row))))));
  }
}

class _Notice extends StatelessWidget {
  final String text;
  final VoidCallback? retry;
  const _Notice(this.text, {this.retry});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.all(22),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.info_outline_rounded, size: 30),
        const SizedBox(height: 12),
        Text(text, textAlign: TextAlign.center),
        if (retry != null)
          TextButton(onPressed: retry, child: const Text('Try again')),
      ]));
}

class _Panel extends StatelessWidget {
  final List<Widget> children;
  const _Panel(this.children);
  @override
  Widget build(BuildContext context) => Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side:
              BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
      child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children)));
}

Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(text,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)));

class _Entry extends StatelessWidget {
  final AttendanceRecord row;
  final bool team;
  const _Entry(this.row, {this.team = false});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final tone = row.isEarlyDeparture ||
            row.isLate ||
            row.status != AttendanceRecordStatus.present
        ? _orange
        : _green;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          if (MediaQuery.sizeOf(context).width >= 430) ...[
            Container(
                width: 46,
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                    color: c.primaryContainer,
                    borderRadius: BorderRadius.circular(12)),
                child: Column(children: [
                  Text(DateFormat('dd').format(row.attendanceDate),
                      style:
                          _type(17, color: c.primary, weight: FontWeight.w700)),
                  Text(DateFormat('MMM').format(row.attendanceDate),
                      style: _type(11, color: c.primary))
                ])),
            const SizedBox(width: 14)
          ],
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(
                    team
                        ? row.employeeName ?? 'Employee'
                        : _date(row.attendanceDate),
                    style: _type(14, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('${_clock(row.checkInTime)} – ${_clock(row.checkOutTime)}',
                    style: _muted(context)),
                if (row.officeName != null)
                  Text(row.officeName!, style: _muted(context, 12)),
                if (row.isEarlyDeparture ||
                    row.isLate && row.status != AttendanceRecordStatus.late)
                  Text(
                      [
                        if (row.isEarlyDeparture) 'Early checkout',
                        if (row.isLate &&
                            row.status != AttendanceRecordStatus.late)
                          'Late'
                      ].join(' · '),
                      style: _type(12, color: tone))
              ])),
          const SizedBox(width: 6),
          ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 98),
              child:
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(
                    row.isCheckedIn
                        ? 'On shift'
                        : _hours(row.totalWorkingMinutes),
                    style: _type(14, weight: FontWeight.w700)),
                const SizedBox(height: 5),
                _badge(context, row.status.displayName, color: tone)
              ]))
        ]));
  }
}

class _Summary extends StatelessWidget {
  final AttendanceSummaryStats stats;
  final bool compact;
  const _Summary(this.stats, {this.compact = false});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final items = [
      ('Present', '${stats.presentCount}', LucideIcons.circleCheck, _green),
      ('Late', '${stats.lateCount}', LucideIcons.clock3, _orange),
      if (!compact) ...[
        (
          'Early',
          '${stats.records.where((r) => r.isEarlyDeparture).length}',
          LucideIcons.logOut,
          const Color(0xffc04f72)
        ),
        (
          'Half days',
          '${stats.records.where((r) => r.status == AttendanceRecordStatus.halfDay).length}',
          LucideIcons.circleDashed,
          _blue
        ),
        (
          'Absent',
          '${stats.absentCount}',
          LucideIcons.circleMinus,
          const Color(0xffc34255)
        )
      ],
      ('Worked', _hours(stats.totalHoursMinutes), LucideIcons.timer, c.primary),
      (
        'Overtime',
        _hours(stats.totalOvertimeMinutes),
        LucideIcons.timerReset,
        _blue
      ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final large = MediaQuery.textScalerOf(context).scale(14) > 16;
      final metrics = [
        if (!compact &&
            constraints.maxWidth < (large ? 152 : 126) * items.length)
          (
            'Entries',
            '${stats.records.length}',
            LucideIcons.calendarDays,
            c.primary
          ),
        ...items
      ];
      final cols = constraints.maxWidth >= (large ? 152 : 126) * metrics.length
          ? metrics.length
          : constraints.maxWidth > 550
              ? 4
              : constraints.maxWidth < 250
                  ? 1
                  : 2;
      return Wrap(runSpacing: cols < 4 ? 12 : 18, spacing: 8, children: [
        for (final item in metrics)
          SizedBox(
              width: (constraints.maxWidth - 8 * (cols - 1)) / cols,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              color: item.$4.withValues(alpha: .12)),
                          child: Icon(item.$3,
                              size: 16,
                              color: c.brightness == Brightness.dark
                                  ? Color.lerp(item.$4, Colors.white, .45)
                                  : item.$4)),
                      const SizedBox(width: 7),
                      Expanded(child: Text(item.$1, style: _muted(context, 13)))
                    ]),
                    SizedBox(height: cols < 4 ? 4 : 9),
                    Text(item.$2,
                        style:
                            _type(cols < 4 ? 18 : 21, weight: FontWeight.w700))
                  ])),
        if (stats.records.any((r) => r.isCheckedIn))
          SizedBox(
              width: constraints.maxWidth,
              child: Text('Worked hours and overtime update after checkout.',
                  style: _muted(context, 12))),
      ]);
    });
  }
}
