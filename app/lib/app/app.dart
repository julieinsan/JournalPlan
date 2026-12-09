import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_providers.dart';
import 'providers.dart';
import 'router.dart';
import 'theme.dart';
import '../sync/engine/sync_controller.dart';

class JournalPlanApp extends ConsumerStatefulWidget {
  const JournalPlanApp({super.key, this.themeMode = ThemeMode.system});

  final ThemeMode themeMode;

  @override
  ConsumerState<JournalPlanApp> createState() => _JournalPlanAppState();
}

class _JournalPlanAppState extends ConsumerState<JournalPlanApp> {
  @override
  void initState() {
    super.initState();
    // Silent sign-in from stored tokens; the router waits on AuthUnknown.
    ref.read(authServiceProvider).restore();
  }

  /// Unfinished to-dos from earlier days move to today: once startup is
  /// done, and whenever the date changes (midnight, or resuming the next
  /// morning).
  void _carryOver() {
    if (!ref.read(startupProvider).hasValue) return;
    ref.read(todoRepositoryProvider).carryOver();
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(startupProvider, (_, _) => _carryOver())
      ..listen(todayProvider, (_, _) => _carryOver())
      // Keeps sync running (triggers, timers) for as long as the app is.
      ..listen(syncControllerProvider, (_, _) {});
    return MaterialApp.router(
      title: 'JournalPlan',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: widget.themeMode,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
