import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salesapp/core/router/app_router.dart';
import 'package:salesapp/features/auth/providers/auth_provider.dart';
import 'package:salesapp/features/auth/screens/login_screen.dart';
import 'package:salesapp/features/auth/screens/splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('App router starts, opens login and protects admin deep links',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(null)),
    ]);
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    addTearDown(router.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pump();
    expect(find.byType(SplashScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);

    final link = Uri.parse('${AppRoutes.accessControl}?userId=test-user');
    final match = router.configuration.findMatch(link);
    expect(match.isError, isFalse);
    expect(match.matches, hasLength(1));
    expect(match.uri.queryParameters['userId'], 'test-user');
    router.go(link.toString());
    await tester.pumpAndSettle();
    expect(router.state.uri.path, AppRoutes.login);
    expect(tester.takeException(), isNull);
  });

  test('Customer phone routes and office routes are distinct', () {
    for (final path in ['/customer/dashboard', '/product/p1', '/invoices']) {
      expect(AppRoutes.isCustomerPortal(path), isTrue, reason: path);
    }
    for (final path in [
      AppRoutes.createCustomer,
      AppRoutes.customers,
      AppRoutes.customerDetailPath('c1'),
      AppRoutes.products,
      AppRoutes.productInterests,
    ]) {
      expect(AppRoutes.isCustomerPortal(path), isFalse, reason: path);
    }
  });

  for (final width in [320, 375, 768, 1024, 1440]) {
    testWidgets('Switch login forms and validate empty fields at width $width',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), 740);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: LoginScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Customer Login'), findsOneWidget);

      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Office Staff? Login here');
      expect(find.text('Office Login'), findsOneWidget);
      await tap('Sign In');
      expect(find.text('Email or username is required'), findsOneWidget);
      expect(find.text('Password is required'), findsOneWidget);
      await tap('Customer? Login here');
      expect(find.text('Customer Login'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
