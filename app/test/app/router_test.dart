import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/app.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/app/router.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/auth/auth_service.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:material_ui/material_ui.dart';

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
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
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
}
