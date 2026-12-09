import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_providers.dart';
import 'providers.dart';
import 'theme.dart';
import '../auth/auth_service.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/journal/journal_merge_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/today/today_screen.dart';
import '../features/week_setup/week_setup_screen.dart';

abstract final class Routes {
  static const today = '/';
  static const starting = '/starting';
  static const signIn = '/sign-in';
  static const settings = '/settings';

  /// `?week=2026-W50` picks the week; without it, [setupTargetWeek].
  static const weekSetup = '/week-setup';
  static String weekSetupFor(String isoWeek) => '$weekSetup?week=$isoWeek';

  /// `?date=2026-12-03`: the journal merge view for that day.
  static const journalMerge = '/journal-merge';
  static String journalMergeFor(String date) => '$journalMerge?date=$date';
}

/// Where the app should be, given sign-in state and whether startup
/// ([startupProvider]) is [ready]. Pure, so it's tested directly.
String? authRedirect({
  required AuthState auth,
  required bool offline,
  required String location,
  bool ready = true,
}) {
  final target = switch (auth) {
    _ when !ready => Routes.starting,
    AuthUnknown() => Routes.starting,
    SignedOut() when !offline => Routes.signIn,
    _ => null,
  };
  if (target != null) return location == target ? null : target;
  // Signed in or offline: leave the gate screens.
  if (location == Routes.starting || location == Routes.signIn) {
    return Routes.today;
  }
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref
    ..listen(authStateProvider, (_, _) => refresh.value++)
    ..listen(offlineModeProvider, (_, _) => refresh.value++)
    ..listen(startupProvider, (_, _) => refresh.value++);

  final router = GoRouter(
    initialLocation: Routes.today,
    refreshListenable: refresh,
    redirect: (context, state) => authRedirect(
      auth: ref.read(authStateProvider),
      offline: ref.read(offlineModeProvider),
      location: state.matchedLocation,
      ready: ref.read(startupProvider).hasValue,
    ),
    routes: [
      GoRoute(path: Routes.today, builder: (_, _) => const TodayScreen()),
      GoRoute(path: Routes.starting, builder: (_, _) => const _Starting()),
      GoRoute(path: Routes.signIn, builder: (_, _) => const SignInScreen()),
      GoRoute(path: Routes.settings, builder: (_, _) => const SettingsScreen()),
      GoRoute(
        path: Routes.journalMerge,
        builder: (_, state) =>
            JournalMergeScreen(date: state.uri.queryParameters['date'] ?? ''),
      ),
      GoRoute(
        path: Routes.weekSetup,
        builder: (_, state) =>
            WeekSetupScreen(isoWeek: state.uri.queryParameters['week']),
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

/// Shown while startup work and the silent sign-in run. Blank for the first
/// moment (usually all it takes), then says what it's waiting for, so a
/// stall is never just an empty window. A startup failure shows the error
/// and a retry button.
class _Starting extends ConsumerStatefulWidget {
  const _Starting();

  @override
  ConsumerState<_Starting> createState() => _StartingState();
}

class _StartingState extends ConsumerState<_Starting> {
  static const _quietFor = Duration(milliseconds: 800);
  late final Timer _timer;
  bool _showStatus = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_quietFor, () => setState(() => _showStatus = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final startup = ref.watch(startupProvider);
    final c = context.jp;
    final text = Theme.of(context).textTheme;

    final Widget body;
    if (startup.hasError) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('JournalPlan couldn’t open its data', style: text.headlineSmall),
          const SizedBox(height: 12),
          SelectableText(
            '${startup.error}',
            textAlign: TextAlign.center,
            style: text.bodySmall,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => ref.invalidate(startupProvider),
            child: const Text('Try again'),
          ),
        ],
      );
    } else if (_showStatus) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: c.teal),
          ),
          const SizedBox(height: 12),
          Text(
            startup.isLoading
                ? 'Opening your planner…'
                : 'Checking your Google sign-in…',
            style: text.bodyMedium?.copyWith(color: c.inkMuted),
          ),
        ],
      );
    } else {
      body = const SizedBox.shrink();
    }
    return Scaffold(
      body: Center(
        child: Padding(padding: const EdgeInsets.all(24), child: body),
      ),
    );
  }
}
