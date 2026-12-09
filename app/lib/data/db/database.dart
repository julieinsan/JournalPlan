import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'tables.dart';

export 'tables.dart';

part 'database.g.dart';

/// Phase 1 tables. Later phases add goals, months, prompts, creative pieces
/// and the FTS index through migrations.
@DriftDatabase(
  tables: [
    Habits,
    Weeks,
    WeekHabits,
    Days,
    Todos,
    HabitChecks,
    JournalEntries,
    AudioClips,
    Settings,
    Outbox,
    SyncState,
    DriveFiles,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// The on-device database (Application Support / app documents).
  ///
  /// Shared across isolates, so Android's background sync job and the app
  /// can both have it open.
  factory AppDatabase.open() => AppDatabase(
    driftDatabase(
      name: 'journalplan',
      native: const DriftNativeOptions(shareAcrossIsolates: true),
    ),
  );

  @override
  int get schemaVersion => 3;

  /// The highest `updatedAt` stamp in any synced table, or null when empty.
  /// Seeds the HLC at startup.
  Future<String?> latestStamp() async {
    const synced = [
      'habits',
      'weeks',
      'week_habits',
      'days',
      'todos',
      'habit_checks',
      'journal_entries',
      'audio_clips',
    ];
    final union = synced
        .map((t) => 'SELECT MAX(updated_at) AS s FROM $t')
        .join(' UNION ALL ');
    final row = await customSelect('SELECT MAX(s) AS s FROM ($union)')
        .getSingle();
    return row.read<String?>('s');
  }

  Future<void> _createWeekHabitsIndex() => customStatement(
    'CREATE INDEX IF NOT EXISTS week_habits_by_week '
    'ON week_habits (iso_week, sort_order)',
  );

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX todos_by_date ON todos (date, sort_order)',
      );
      await customStatement(
        'CREATE INDEX habit_checks_by_date ON habit_checks (date)',
      );
      await customStatement(
        'CREATE INDEX journal_by_date ON journal_entries (date)',
      );
      await customStatement('CREATE INDEX audio_by_date ON audio_clips (date)');
      await _createWeekHabitsIndex();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // M1.5 weekly setup.
        await m.addColumn(weeks, weeks.setupDoneAt);
        await _createWeekHabitsIndex();
      }
      if (from < 3) {
        // M1.6 sync engine.
        await m.addColumn(days, days.fieldStamps);
        await m.addColumn(outbox, outbox.version);
        await m.addColumn(driveFiles, driveFiles.content);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
