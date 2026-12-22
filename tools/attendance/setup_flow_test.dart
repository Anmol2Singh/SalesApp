// Run explicitly with Flutter and Node, see docs/attendance.md.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:salesapp/core/auth/user_permissions_provider.dart';
import 'package:salesapp/core/models/profile.dart';
import 'package:salesapp/core/models/user_role.dart';
import 'package:salesapp/core/providers/supabase_provider.dart';
import 'package:salesapp/core/router/app_router.dart';
import 'package:salesapp/features/attendance/check_in/services/attendance_location_service.dart';
import 'package:salesapp/features/attendance/providers/attendance_providers.dart';
import 'package:salesapp/features/auth/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Auth extends Fake implements GoTrueClient {
  late Profile actor;
  @override
  User get currentUser => User(
      id: actor.id,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-01-01');
}

// Keep the app's real repository, request encoding and result parsing.
// Only identity, GPS and the transport boundary use test substitutes.
class _LocalClient extends Fake implements SupabaseClient {
  @override
  final _Auth auth = _Auth();
  late final Process _node;
  final _pending = Queue<Completer<Map>>();
  late final PostgrestClient _rest;
  final errors = <String>[];

  Future<void> start() async {
    _node = await Process.start('node', ['tools/attendance/local_rpc.mjs']);
    _node.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (line.length < 250) errors.add(line);
    });
    _node.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      final reply = jsonDecode(line) as Map;
      if (reply.containsKey('error')) errors.add(reply['error']);
      _pending.removeFirst().complete(reply);
    });
    _rest =
        PostgrestClient('http://local.invalid', httpClient: MockClient((req) {
      final done = Completer<Map>();
      _pending.add(done);
      _node.stdin.writeln(jsonEncode({
        'uid': auth.actor.id,
        'name': req.url.pathSegments.last,
        'params': req.body.isEmpty ? {} : jsonDecode(req.body)
      }));
      return done.future.then((reply) => http.Response(
            jsonEncode(reply.containsKey('error')
                ? {'code': 'P0001', 'message': reply['error']}
                : reply['data']),
            reply.containsKey('error') ? 400 : 200,
            request: req,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ));
    }));
  }

  @override
  PostgrestFilterBuilder<T> rpc<T>(String fn,
          {Map<String, dynamic>? params, get = false}) =>
      _rest.rpc<T>(fn, params: params, get: get);

  Future<void> close() async {
    _node.stdin.writeln('end');
    // The child closes its pipes after receiving the final line.
    // On Windows waiting for stdin.close here can stall after Flutter's test clock stops.
    await _rest.dispose().timeout(const Duration(seconds: 4));
    expect(
        await _node.exitCode.timeout(const Duration(seconds: 8), onTimeout: () {
          _node.kill();
          return -1;
        }),
        0,
        reason: errors.join(' '));
  }
}

void main() {
  final db = _LocalClient();
  setUpAll(db.start);
  tearDownAll(db.close);
  testWidgets(
      'Admin assigns a real shift, staff clock in, pause and finish, manager checks the same record',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var latitude = 18.52;

    Future<void> settle() async {
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (db._pending.isNotEmpty) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 35)));
        } else if (!tester.binding.hasScheduledFrame && i > 2) {
          break;
        }
      }
      expect(db._pending, isEmpty, reason: db.errors.join(' '));
    }

    Future<void> open(int index, UserRole role, String path) async {
      final actor = Profile(
          id: '0000000$index-0000-0000-0000-000000000000',
          fullName: 'Test $index',
          email: 'staff$index@local.test',
          roles: [role],
          isActive: true,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026));
      await tester.pumpWidget(const SizedBox.shrink());
      db.auth.actor = actor;
      final scope = ProviderContainer(overrides: [
        supabaseClientProvider.overrideWithValue(db),
        authStateProvider.overrideWith((ref) => Stream.value(actor)),
        currentUserOverridesProvider.overrideWith((ref) async => {}),
        attendanceLocationProvider.overrideWithValue(() async => LocationResult(
            isSuccess: true,
            latitude: latitude,
            longitude: 73.85,
            accuracy: 7)),
      ]);
      addTearDown(scope.dispose);
      await scope.read(authStateProvider.future);
      final router = scope.read(routerProvider);
      addTearDown(router.dispose);
      router.go(path);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: scope, child: MaterialApp.router(routerConfig: router)));
      await settle();
    }

    Future<void> tap(String label) async {
      final button = find.text(label);
      expect(button, findsOneWidget,
          reason:
              '$label • ${db.errors} • ${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}');
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await settle();
    }

    Future<void> form(List<String> values) async {
      final fields = find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextFormField));
      expect(fields, findsNWidgets(values.length));
      for (var i = 0; i < values.length; i++) {
        await tester.enterText(fields.at(i), values[i]);
      }
      await tap('Save');
      expect(find.byType(AlertDialog), findsNothing,
          reason: db.errors.join(' '));
      await tester.pump(const Duration(seconds: 5));
      await settle();
    }

    await open(2, UserRole.sales, AppRoutes.attendanceCheckIn);
    expect(find.text('Check in'), findsNothing);
    expect(find.textContaining('assign an office and shift first'),
        findsOneWidget);
    await open(0, UserRole.superAdmin, AppRoutes.attendanceDashboard);
    await tap('Attendance setup');
    await tap('Add office');
    await form(['Local office', 'Test Road', '18.52', '73.85', '150']);
    await tap('Add shift');
    await form(['Morning', '09:00', '18:00', '8', '15']);
    await tap('Test 2');
    for (final option
        in ['Local office', 'Morning', 'Test 1'].asMap().entries) {
      final field = find.byType(DropdownButtonFormField<String>).at(option.key);
      await tester.ensureVisible(field);
      await tester.tap(field);
      await settle();
      await tester.tap(find.text(option.value).last);
      await settle();
    }
    await tap('Save');
    expect(find.textContaining('Local office · Morning'), findsOneWidget,
        reason: db.errors.join(' '));
    await open(2, UserRole.sales, AppRoutes.attendanceDashboard);
    await tap('Go to check-in');
    expect(find.textContaining('Morning'), findsOneWidget);
    latitude = 18.7;
    await tap('Check in');
    expect(db.errors.single, contains('Outside'));
    expect(find.text('Check in'), findsOneWidget);
    latitude = 18.52;
    await tap('Check in');
    await tap('Start break');
    expect(find.text('Check out'), findsNothing);
    await tap('End break');
    await tap('Check out');
    await tap('Confirm checkout');
    expect(find.text('Checked out'), findsOneWidget);
    await tap('Reports');
    expect(find.textContaining('Local office'), findsOneWidget);
    await open(1, UserRole.manager, AppRoutes.attendanceDashboard);
    expect(find.text('Attendance setup'), findsNothing);
    await tap('Team attendance');
    expect(find.text('Test 2'), findsOneWidget);
    expect(find.textContaining('Local office'), findsOneWidget);
    await open(0, UserRole.superAdmin, AppRoutes.attendanceAdmin);
    Future<void> edit(String kind, String oldName, String newName) async {
      final button = find.byTooltip('Edit $kind');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await settle();
      expect(find.text('Edit $kind'), findsOneWidget);
      final fields = find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextFormField));
      expect(
          tester
              .widget<TextField>(find.descendant(
                  of: fields.first, matching: find.byType(TextField)))
              .controller
              ?.text,
          oldName);
      await tester.enterText(fields.first, newName);
      await tap('Save changes');
      expect(find.byType(AlertDialog), findsNothing,
          reason: db.errors.join(' '));
      expect(find.text(newName), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await settle();
    }

    await edit('office', 'Local office', 'Second floor');
    await edit('shift', 'Morning', 'Weekday');
    await open(2, UserRole.sales, AppRoutes.attendanceDashboard);
    expect(find.textContaining('Second floor'), findsOneWidget);
    expect(find.text('Weekday'), findsOneWidget);
    await tap('Reports');
    expect(find.textContaining('Local office'), findsOneWidget);
    expect(db.errors, hasLength(1));
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
