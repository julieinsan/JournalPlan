import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/app.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/app/router.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/auth/auth_service.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_db.dart';

import '../support/fake_auth.dart';

void main() {
  group('authRedirect', () {
    const signedIn = SignedIn(email: 'a@b.c');
    const signedOut = SignedOut();
    final cases = <(AuthState, bool, String, String?)>[
      (const AuthUnknown(), false, '/', Routes.starting),
      (const AuthUnknown(), false, Routes.starting, null),
      (signedOut, false, '/', Routes.signIn),
      (signedOut, false, Routes.settings, Routes.signIn),
      (signedOut, false, Routes.signIn, null),
      (signedOut, true, '/', null), // offline: stay
      (signedOut, true, Routes.signIn, Routes.today),
      (signedIn, false, Routes.signIn, Routes.today),
      (signedIn, false, Routes.starting, Routes.today),
      (signedIn, false, Routes.settings, null),
    ];
    test('startup not done: hold on the starting screen, even signed in', () {
      expect(
        authRedirect(
          auth: signedIn,
          offline: false,
          location: '/',
          ready: false,
        ),
        Routes.starting,
      );
      expect(
        authRedirect(
          auth: signedOut,
          offline: true,
          location: Routes.starting,
          ready: false,
        ),
        isNull,
      );
    });

    for (final (auth, offline, at, expected) in cases) {
      test('${auth.runtimeType} offline=$offline at $at → $expected', () {
        expect(
          authRedirect(auth: auth, offline: offline, location: at),
          expected,
        );
      });
    }
  });

  group('sign-in flow', () {
    setUpAll(() => initializeDateFormatting());

    Future<FakeAuthService> pump(
      WidgetTester tester,
      FakeAuthService auth,
    ) async {
      final db = widgetTestDatabase(tester);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            hlcProvider.overrideWithValue(Hlc('test-0001')),
            clockProvider.overrideWithValue(() => DateTime(2026, 12, 3, 9)),
            authServiceProvider.overrideWithValue(auth),
            oauthConfigProvider.overrideWithValue(testOAuthConfig),
            driveGatewayProvider.overrideWithValue(null),
          ],
          child: const JournalPlanApp(themeMode: ThemeMode.light),
        ),
      );
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets(
      'signed out opens on the sign-in screen; signing in goes to Today',
      (tester) async {
        final auth = await pump(
          tester,
          FakeAuthService(restoreTo: const SignedOut()),
        );
        expect(find.text('Sign in with Google'), findsOneWidget);

        await tester.tap(find.text('Sign in with Google'));
        await tester.pumpAndSettle();
        expect(auth.signInCalls, 1);
        expect(find.byKey(const Key('block-todos')), findsOneWidget);
        expect(find.textContaining('julie@example.com'), findsOneWidget);
      },
    );

    testWidgets('a failed sign-in stays on the screen and shows why', (
      tester,
    ) async {
      await pump(
        tester,
        FakeAuthService(
          restoreTo: const SignedOut(),
          signInTo: const SignedOut(error: 'Sign-in was cancelled.'),
        ),
      );
      await tester.tap(find.text('Sign in with Google'));
      await tester.pumpAndSettle();
      expect(find.text('Sign-in was cancelled.'), findsOneWidget);
      expect(find.text('Sign in with Google'), findsOneWidget);
    });

    testWidgets('"Not now" opens Today in offline mode', (tester) async {
      await pump(tester, FakeAuthService(restoreTo: const SignedOut()));
      await tester.tap(find.text('Not now, use offline'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('block-todos')), findsOneWidget);
      expect(find.textContaining('Offline'), findsOneWidget);
    });

    testWidgets('signing out from Settings returns to the sign-in screen', (
      tester,
    ) async {
      final auth = await pump(tester, FakeAuthService());
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account')), findsOneWidget);

      await tester.tap(find.text('Sign out on this device'));
      await tester.pumpAndSettle();
      expect(auth.signOutCalls, 1);
      expect(find.text('Sign in with Google'), findsOneWidget);
    });
  });

  group('startup', () {
    setUpAll(() => initializeDateFormatting());

    /// Pumps the app with [startup] standing in for the real startup work.
    Future<void> pumpWith(
      WidgetTester tester,
      Future<Hlc> Function() startup,
    ) async {
      final db = widgetTestDatabase(tester);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            startupProvider.overrideWith((_) => startup()),
            clockProvider.overrideWithValue(() => DateTime(2026, 12, 3, 9)),
            authServiceProvider.overrideWithValue(FakeAuthService()),
          ],
          child: const JournalPlanApp(themeMode: ThemeMode.light),
        ),
      );
    }

    testWidgets('a slow start says so instead of a blank window', (
      tester,
    ) async {
      final gate = Completer<Hlc>();
      await pumpWith(tester, () => gate.future);
      await tester.pump();
      expect(find.text('Opening your planner…'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Opening your planner…'), findsOneWidget);
      expect(find.byKey(const Key('block-todos')), findsNothing);

      gate.complete(Hlc('test-0001'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('block-todos')), findsOneWidget);
    });

    testWidgets('a failed start shows the error and can retry', (tester) async {
      var attempts = 0;
      await pumpWith(tester, () async {
        attempts++;
        if (attempts == 1) throw StateError('database is locked');
        return Hlc('test-0001');
      });
      await tester.pumpAndSettle();
      expect(find.text('JournalPlan couldn’t open its data'), findsOneWidget);
      expect(find.textContaining('database is locked'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.byKey(const Key('block-todos')), findsOneWidget);
    });
  });
}
