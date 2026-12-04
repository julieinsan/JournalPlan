import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_providers.dart';
import 'router.dart';
import 'theme.dart';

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

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'JournalPlan',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    themeMode: widget.themeMode,
    routerConfig: ref.watch(routerProvider),
  );
}
