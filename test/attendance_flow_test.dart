import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salesapp/core/models/profile.dart';
import 'package:salesapp/core/models/user_role.dart';
import 'package:salesapp/core/router/app_router.dart';
import 'package:salesapp/features/attendance/check_in/services/attendance_location_service.dart';
import 'package:salesapp/features/attendance/models/attendance_record_model.dart';
import 'package:salesapp/features/attendance/providers/attendance_providers.dart';
import 'package:salesapp/features/attendance/repositories/attendance_repository.dart';
import 'package:salesapp/features/attendance/widgets/attendance_workspace.dart';
import 'package:salesapp/features/attendance/reports/services/attendance_pdf_report_service.dart';
import 'package:salesapp/features/auth/providers/auth_provider.dart';

const gps = LocationResult(
    isSuccess: true, latitude: 18.5, longitude: 73.8, accuracy: 8);

class _Repository extends Fake implements AttendanceRepository {
  final String role;
  _Repository([this.role = 'employee']);
  Json? record;
  int calls = 0;
  int homeReads = 0, setupReads = 0, requestReads = 0;
  final ranges = <AttendanceRange>[];
  Completer<void>? pending;
  String officeName = 'Main office';
  bool fail = false;
  bool flexible = false;
  String day = '2026-12-21';
  String now = '2026-12-21T05:00:00Z';
  @override
  Future<AttendanceHome> home() async {
    homeReads++;
    if (pending != null) await pending!.future;
    if (fail) throw TimeoutException('offline');
    return AttendanceHome.fromJson({
      'day': day,
      'now': now,
      'employee': {
        'id': 'staff',
        'employee_code': 'EMP001',
        'full_name': 'Test employee',
        'attendance_role': role,
        if (flexible) 'manager_name': 'Test manager',
        'joining_date': '2026-01-01'
      },
      'office': {
        'id': 'office',
        'name': officeName,
        'address': 'Market Road',
        'latitude': 18.5,
        'longitude': 73.8,
        'geofence_radius_meters': 150
      },
      'shift': {
        'id': 'day',
        'name': 'Day shift',
        'start_time': flexible ? '09:30:00' : '09:00:00',
        'grace_period_minutes': flexible ? 30 : 15,
        'flexible_start': flexible,
        'sunday_off': flexible,
        'end_time': '18:00:00'
      },
      'record': record,
      'corrections': [],
    });
  }

  @override
  Future<List<AttendanceRecord>> list(DateTime from, DateTime to,
      {bool team = false}) async {
    ranges.add((from: from, to: to, team: team));
    return [if (record != null) AttendanceRecord.fromJson(record!)];
  }

  @override
  Future<List<Json>> requests() async {
    requestReads++;
    return [];
  }

  @override
  Future<Json> setup() async {
    setupReads++;
    return {
      'staff': [
        {'full_name': 'Test employee', 'role': 'sales', 'id': 'a'}
      ],
      'offices': [],
      'shifts': []
    };
  }

  @override
  Future<void> punch(
      String event, String? id, double lat, double lng, double accuracy) async {
    calls++;
    if (event == 'check_in') {
      record = {
        'id': 'row',
        'employee_id': 'staff',
        'check_in_time': '2026-12-21T04:00:00Z',
        'attendance_date': '2026-12-21'
      };
    } else if (event == 'break_start') {
      record!['break_started_at'] = '2026-12-21T04:45:00Z';
    } else if (event == 'break_end') {
      record!['break_started_at'] = null;
      record!['break_seconds'] = 900;
    } else {
      record!['check_out_time'] = '2026-12-21T05:00:00Z';
      record!['total_working_minutes'] = 45;
    }
  }
}

Future<void> _render(WidgetTester tester, _Repository repo, String path,
    {Future<LocationResult> Function()? location,
    bool access = true,
    double width = 320,
    double height = 720,
    bool dark = false,
    double textScale = 1}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final profile = Profile(
      id: 'staff',
      fullName: 'Test employee',
      email: 'test@example.test',
      roles: const [UserRole.sales],
      isActive: true,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026));
  await tester.pumpWidget(ProviderScope(
      overrides: [
        currentProfileProvider.overrideWithValue(profile),
        attendanceAllowedProvider.overrideWithValue(access),
        attendanceRepositoryProvider.overrideWithValue(repo),
        attendanceLocationProvider
            .overrideWithValue(location ?? () async => gps),
      ],
      child: MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!),
          home: AttendanceWorkspace(path: path))));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final path in [
    AppRoutes.attendanceDashboard,
    AppRoutes.attendanceCheckIn,
    AppRoutes.attendanceReports,
    AppRoutes.attendanceAdmin,
    AppRoutes.attendanceManager
  ]) {
    testWidgets('Refresh reloads the visible data once on $path',
        (tester) async {
      final repo = _Repository('admin');
      await _render(tester, repo, path, width: 1024);
      if (path == AppRoutes.attendanceReports) {
        await tester.tap(find.byTooltip('Previous month'));
        await tester.pumpAndSettle();
        expect(repo.ranges.last.from, DateTime(2026, 11));
      }
      final lists = repo.ranges.length;
      final before = repo.homeReads;
      repo.pending = Completer<void>();
      repo.officeName = 'New office';
      final refresh = find.byTooltip('Refresh attendance');
      await tester.tap(refresh);
      await tester.pump();
      expect(find.bySemanticsLabel('Refreshing'), findsWidgets);
      await tester.tap(refresh);
      await tester.pump();
      expect(repo.homeReads, before + 1);
      repo.pending!.complete();
      await tester.pumpAndSettle();
      expect(repo.homeReads, before + 1);
      if (path == AppRoutes.attendanceAdmin) expect(repo.setupReads, 2);
      if (path == AppRoutes.attendanceManager) expect(repo.requestReads, 2);
      if (path == AppRoutes.attendanceReports)
        expect(repo.ranges.last.from, DateTime(2026, 11));
      if (lists > 0) expect(repo.ranges.length, lists + 1);
      if (path == AppRoutes.attendanceCheckIn ||
          path == AppRoutes.attendanceDashboard) {
        expect(find.textContaining('New office'), findsWidgets);
      }
      expect(repo.calls, 0);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Failed manual refresh can retry without a punch',
      (tester) async {
    final repo = _Repository();
    await _render(tester, repo, AppRoutes.attendanceCheckIn);
    repo.fail = true;
    await tester.tap(find.byTooltip('Refresh attendance'));
    await tester.pumpAndSettle();
    expect(find.text('Could not refresh. Please try again.'), findsOneWidget);
    repo.fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Check in'), findsOneWidget);
    expect(repo.calls, 0);
  });

  test('GPS rejects unavailable, simulated and imprecise positions', () {
    for (final location in const [
      LocationResult(isSuccess: false),
      LocationResult(isSuccess: true),
      LocationResult(
          isSuccess: true, latitude: 18, longitude: 73, accuracy: 500),
      LocationResult(
          isSuccess: true,
          latitude: 18,
          longitude: 73,
          accuracy: 8,
          isMocked: true),
      LocationResult(isSuccess: true, latitude: 91, longitude: 73, accuracy: 8),
    ]) {
      expect(AttendanceLocationService.validate(location, 150), isNotNull);
    }
    expect(AttendanceLocationService.validate(gps, 150), isNull);
  });
  test('Office calendar uses IST across UTC midnight and month boundaries', () {
    expect(dayKey(officeTime(DateTime.parse('2026-01-31T18:30:00Z'))),
        '2026-02-01');
    expect(dayKey(officeTime(DateTime.parse('2026-01-31T18:29:59Z'))),
        '2026-01-31');
  });
  test('Closed shifts keep logged break time, totals and export a local PDF',
      () async {
    final repo = _Repository();
    for (final event in ['check_in', 'break_start', 'break_end', 'check_out']) {
      await repo.punch(event, 'row', 18, 73, 8);
    }
    final home = await repo.home();
    final records = await repo.list(home.day, home.day);
    expect(home.workedMinutes(home.serverTime), 45);
    expect(summarize(records, home.day).totalHoursFormatted, '00:45 hrs');
    final pdf = await AttendancePdfReportService.generateAttendancePdfBytes(
        employee: home.employee,
        records: records,
        periodStart: home.day,
        periodEnd: home.day);
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
  });
  testWidgets('A permission denial never writes a fallback office location',
      (tester) async {
    final repo = _Repository();
    await _render(tester, repo, AppRoutes.attendanceCheckIn,
        location: () async =>
            const LocationResult(isSuccess: false, errorMessage: 'GPS denied'));
    await tester.ensureVisible(find.text('Check in'));
    await tester.tap(find.text('Check in'));
    await tester.pumpAndSettle();
    expect(repo.calls, 0);
    expect(find.text('GPS denied'), findsOneWidget);
  });
  testWidgets('Sunday off hides clock actions without recording attendance',
      (tester) async {
    final repo = _Repository()
      ..flexible = true
      ..day = '2026-12-27'
      ..now = '2026-12-27T05:00:00Z';
    await _render(tester, repo, AppRoutes.attendanceCheckIn);
    expect(find.text('Weekly off'), findsOneWidget);
    expect(find.text('Check in'), findsNothing);
    expect(repo.calls, 0);
  });
  testWidgets('A flexible shift opens at 9:30 IST on the server clock',
      (tester) async {
    final repo = _Repository()
      ..flexible = true
      ..now = '2026-12-21T03:59:50Z';
    await _render(tester, repo, AppRoutes.attendanceCheckIn);
    expect(find.textContaining('Check-in opens at 9:30'), findsOneWidget);
    expect(find.text('Check in'), findsNothing);
    repo.now = '2026-12-21T04:00:02Z';
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
    expect(find.text('Check in'), findsOneWidget);
    expect(repo.calls, 0);
  });
  testWidgets('Target checkout includes real breaks and warns about Early',
      (tester) async {
    final repo = _Repository()..flexible = true;
    for (final event in ['check_in', 'break_start', 'break_end']) {
      await repo.punch(event, 'row', 18, 73, 8);
    }
    await _render(tester, repo, AppRoutes.attendanceCheckIn);
    expect(find.textContaining('09:30–10:00'), findsOneWidget);
    expect(find.text('Reporting manager'), findsOneWidget);
    expect(find.text('Test manager'), findsOneWidget);
    expect(find.textContaining('Target checkout · 5:45:00'), findsOneWidget);
    await tester.tap(find.text('Check out'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('marked Early.')),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.calls, 3);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'Only one check-in and one break action per tap, then checkout confirmation',
      (tester) async {
    final repo = _Repository();
    final position = Completer<LocationResult>();
    await _render(tester, repo, AppRoutes.attendanceCheckIn,
        location: () => position.future);
    await tester.tap(find.text('Check in'));
    await tester.tap(find.text('Check in'));
    position.complete(gps);
    await tester.pumpAndSettle();
    expect(repo.calls, 1);
    for (final label in [
      'Start break',
      'End break',
      'Check out',
      'Confirm checkout'
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(repo.calls, 4);
    expect(find.text('Checked out'), findsOneWidget);
    expect(find.text('Check in'), findsNothing);
  });
  testWidgets('Direct staff links cannot open manager or setup screens',
      (tester) async {
    await _render(tester, _Repository(), AppRoutes.attendanceAdmin);
    expect(find.text('Add office'), findsNothing);
    expect(find.textContaining('not available for your role'), findsOneWidget);
  });
  testWidgets('Disabled attendance permission blocks all punches',
      (tester) async {
    await _render(tester, _Repository(), AppRoutes.attendanceCheckIn,
        access: false);
    expect(find.textContaining('access unavailable'), findsOneWidget);
    expect(find.text('Check in'), findsNothing);
  });
  testWidgets('A failed home load is retryable and never displayed as absent',
      (tester) async {
    final repo = _Repository()..fail = true;
    await _render(tester, repo, AppRoutes.attendanceDashboard);
    expect(find.text('Try again'), findsOneWidget);
    repo.fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Not checked in'), findsOneWidget);
  });
  for (final size in [
    const Size(390, 844),
    const Size(768, 1024),
    const Size(900, 640),
    const Size(1366, 768)
  ]) {
    testWidgets('Attendance adapts during a shift at $size', (tester) async {
      final repo = _Repository()..flexible = true;
      await repo.punch('check_in', null, 18, 73, 8);
      for (final path in [
        AppRoutes.attendanceDashboard,
        AppRoutes.attendanceCheckIn,
        AppRoutes.attendanceReports
      ]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await _render(tester, repo, path,
            width: size.width, height: size.height, dark: size.width == 900);
        expect(tester.takeException(), isNull);
        final navY = tester.getCenter(find.text('Reports')).dy;
        expect(navY,
            size.width >= 900 ? lessThan(75) : greaterThan(size.height - 75));
        if (path == AppRoutes.attendanceCheckIn) {
          expect(find.text('Start break'), findsOneWidget);
          expect(find.text('Check out'), findsOneWidget);
        } else if (path == AppRoutes.attendanceReports) {
          expect(find.textContaining('update after checkout'), findsOneWidget);
          final cell = find.text('21').last;
          await tester.ensureVisible(cell);
          await tester.pumpAndSettle();
          await tester.tap(cell);
          await tester.pumpAndSettle();
          expect(find.byType(BottomSheet), findsOneWidget);
          expect(
              find.descendant(
                  of: find.byType(BottomSheet),
                  matching: find.text('On shift')),
              findsOneWidget);
          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();
        } else {
          expect(find.text('Manage shift'), findsOneWidget);
        }
      }
      expect(repo.calls, 1);
    });
  }
  testWidgets('Large text fits a compact attendance window', (tester) async {
    final repo = _Repository()..flexible = true;
    for (final path in [
      AppRoutes.attendanceDashboard,
      AppRoutes.attendanceCheckIn,
      AppRoutes.attendanceReports
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await _render(tester, repo, path, textScale: 1.45, height: 640);
      expect(tester.takeException(), isNull);
    }
  });

  for (final path in [
    AppRoutes.attendanceDashboard,
    AppRoutes.attendanceReports,
    AppRoutes.attendanceManager,
    AppRoutes.attendanceAdmin
  ]) {
    testWidgets('Small-screen navigation and forms fit $path', (tester) async {
      await _render(tester, _Repository('admin'), path);
      if (path == AppRoutes.attendanceAdmin) {
        await tester.tap(find.text('Add office'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.text('Required'), findsWidgets);
      } else if (path == AppRoutes.attendanceReports) {
        await tester.tap(find.text('Request correction'));
        await tester.pumpAndSettle();
        expect(find.text('Correct attendance'), findsOneWidget);
      } else if (path == AppRoutes.attendanceManager) {
        await tester.tap(find.text('Corrections'));
        await tester.pumpAndSettle();
        expect(find.textContaining('No requests'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
