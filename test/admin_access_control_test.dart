import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salesapp/core/auth/permission_registry.dart';
import 'package:salesapp/core/auth/user_permissions_provider.dart';
import 'package:salesapp/core/models/profile.dart';
import 'package:salesapp/core/models/user_role.dart';
import 'package:salesapp/core/providers/realtime_provider.dart';
import 'package:salesapp/core/router/app_router.dart';
import 'package:salesapp/features/admin/screens/access_control_screen.dart';
import 'package:salesapp/features/admin/screens/user_management_screen.dart';
import 'package:salesapp/features/assigned_work/providers/assigned_work_providers.dart';
import 'package:salesapp/features/auth/providers/auth_provider.dart';
import 'package:salesapp/features/notifications/providers/notifications_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Profile _staff(String name, UserRole role) => Profile(
      id: role.value,
      fullName: name,
      roles: [role],
      email: '${role.value}@local.test',
      isActive: true,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

class _Permissions extends Fake implements UserPermissionsService {
  final values = <String, bool>{'other.module': true};
  final writes = <String>[];

  @override
  Future<void> saveBatch({
    required String userId,
    required Map<String, bool> upserts,
    required List<String> deletes,
  }) async {
    writes.add(userId);
    values.addAll(upserts);
    for (final key in deletes) {
      values.remove(key);
    }
  }
}

void main() {
  for (final width in [320, 390, 1280]) {
    testWidgets(
        'Admin Panel opens Access Control, staff permissions and back at $width',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), 850);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final admin = _staff(
          'Office Admin', width == 1280 ? UserRole.superAdmin : UserRole.admin);
      final employee = _staff('Test Staff', UserRole.sales);
      final permissions = _Permissions();
      var failOnce = width == 390;
      final container = ProviderContainer(overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(admin)),
        realtimeSubscriptionProvider.overrideWith((ref) {}),
        todayTasksForCurrentUserProvider.overrideWith((ref) async => []),
        currentUserOverridesProvider.overrideWith((ref) async => {}),
        unreadNotificationCountProvider.overrideWithValue(const AsyncData(0)),
        usersListProvider.overrideWith((ref) async => [employee, admin]),
        allUserOverrideCountsProvider.overrideWith((ref) async => {}),
        userPermissionsServiceProvider.overrideWithValue(permissions),
        userOverridesProvider.overrideWith((ref, id) async {
          if (id == employee.id && failOnce) {
            failOnce = false;
            throw StateError('Offline');
          }
          return id == employee.id ? Map.of(permissions.values) : {};
        }),
      ]);
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);
      final router = container.read(routerProvider);
      addTearDown(router.dispose);
      router.go(AppRoutes.userManagement);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Admin Panel'), findsOneWidget);
      await tester.tap(find.text('Access Control'));
      await tester.pumpAndSettle();
      expect(find.byType(AccessControlScreen), findsOneWidget);
      expect(find.text('Access Control Panel'), findsOneWidget);
      await tester.tap(find.text(employee.fullName).first);
      await tester.pumpAndSettle();
      final filter = find.byWidgetPredicate((w) =>
          w is TextField && w.decoration?.hintText == 'Search permissions...');
      if (width == 390) {
        expect(find.text('Could not load permissions for Test Staff.'),
            findsOneWidget);
        expect(filter, findsNothing);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
      }
      await tester.enterText(filter, 'attendance');
      await tester.pumpAndSettle();
      expect(find.text('Attendance'), findsWidgets);
      final toggle = find.byType(Switch);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(permissions.writes, isEmpty);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(permissions.writes, [employee.id]);
      expect(permissions.values,
          {'other.module': true, PermissionKeys.attendanceView: false});
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      if (width < 900) {
        await tester.tap(find.byTooltip('Change User'));
        await tester.pumpAndSettle();
      }
      expect(router.canPop(), isTrue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Admin Panel'), findsOneWidget);
      final direct = find.byKey(ValueKey('staff-access-${employee.id}'));
      await tester.ensureVisible(direct);
      await tester.pumpAndSettle();
      expect(direct.hitTestable(), findsOneWidget);
      await tester.tap(direct);
      await tester.pumpAndSettle();
      expect(router.state.uri.queryParameters['userId'], employee.id);
      expect(find.byType(AccessControlScreen), findsOneWidget);
      expect(filter, findsOneWidget);
      await tester.enterText(filter, 'attendance');
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
