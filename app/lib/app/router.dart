import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_providers.dart';
import '../auth/auth_service.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/today/today_screen.dart';

abstract final class Routes {
  static const today = '/';
  static const starting = '/starting';
  static const signIn = '/sign-in';
  static const settings = '/settings';
}

/// Where the app should be, given sign-in state. Pure, so it's tested
/// directly.
String? authRedirect({
  required AuthState auth,
  required bool offline,
  required String location,
}) {
  final target = switch (auth) {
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
    ..listen(offlineModeProvider, (_, _) => refresh.value++);

  final router = GoRouter(
    initialLocation: Routes.today,
    refreshListenable: refresh,
    redirect: (context, state) => authRedirect(
      auth: ref.read(authStateProvider),
      offline: ref.read(offlineModeProvider),
      location: state.matchedLocation,
    ),
    routes: [
      GoRoute(path: Routes.today, builder: (_, _) => const TodayScreen()),
      GoRoute(path: Routes.starting, builder: (_, _) => const _Starting()),
      GoRoute(path: Routes.signIn, builder: (_, _) => const SignInScreen()),
      GoRoute(path: Routes.settings, builder: (_, _) => const SettingsScreen()),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

class _Starting extends StatelessWidget {
  const _Starting();
  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.expand());
}
