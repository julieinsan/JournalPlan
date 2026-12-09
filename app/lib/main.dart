import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'data/db/database.dart';
import 'sync/engine/background_sync.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  // Nothing is awaited on the database here: the first frame comes first,
  // and startupProvider does the rest behind the starting screen.
  final db = AppDatabase.open();
  // Android only; not awaited, so it never holds up the first frame.
  scheduleBackgroundSync();
  runApp(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const JournalPlanApp(),
    ),
  );
}
