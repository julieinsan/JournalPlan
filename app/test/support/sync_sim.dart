import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/repositories/day_repository.dart';
import 'package:journalplan/data/repositories/habit_repository.dart';
import 'package:journalplan/data/repositories/journal_repository.dart';
import 'package:journalplan/data/repositories/todo_repository.dart';
import 'package:journalplan/data/repositories/week_repository.dart';
import 'package:journalplan/sync/drive/fake_drive_gateway.dart';
import 'package:journalplan/sync/engine/sync_engine.dart';

import 'test_db.dart';

/// Shared "real" time for simulated devices; each device adds its own skew.
class SimClock {
  SimClock(this.time);
  DateTime time;
  void advance(Duration d) => time = time.add(d);
}

/// One simulated device: its own database, clock, repositories and Drive
/// connection, all on the same fake Drive.
class SimDevice {
  SimDevice(this.name, this.drive, this.clock, {this.skew = Duration.zero}) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    hlc = Hlc(name, now: now);
    todos = TodoRepository(db, hlc, now: now);
    habits = HabitRepository(db, hlc, now: now);
    days = DayRepository(db, hlc, now: now);
    journal = JournalRepository(db, hlc, now: now);
    weeks = WeekRepository(db, hlc, now: now);
    engine = SyncEngine(db: db, drive: drive, hlc: hlc, now: now);
  }

  final String name;
  final FakeDriveGateway drive;
  final SimClock clock;
  Duration skew;

  final AppDatabase db = testDatabase();
  late final Hlc hlc;
  late final TodoRepository todos;
  late final HabitRepository habits;
  late final DayRepository days;
  late final JournalRepository journal;
  late final WeekRepository weeks;
  late final SyncEngine engine;

  DateTime now() => clock.time.add(skew);

  Future<SyncReport> sync() => engine.sync();

  Future<int> outboxSize() async => (await db.select(db.outbox).get()).length;

  Future<void> close() => db.close();

  /// Every synced row, as comparable text, table by table, in id order.
  Future<Map<String, List<String>>> dump() async {
    Future<List<String>> all(String table) async => [
      for (final r
          in await db.customSelect('SELECT * FROM $table ORDER BY id').get())
        r.data.toString(),
    ];
    return {
      for (final t in const [
        'habits',
        'weeks',
        'week_habits',
        'days',
        'todos',
        'habit_checks',
        'journal_entries',
      ])
        t: await all(t),
    };
  }
}
