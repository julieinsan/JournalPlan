import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:sqlite3/sqlite3.dart';

/// Databases already on the devices are schema v1; opening them with this
/// build must upgrade them in place without losing rows.
void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('jp-migration');
    file = File('${dir.path}/journalplan.sqlite');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('v1 → current adds weeks.setup_done_at and the week_habits index', () async {
    // Make a current database, then turn it back into v1.
    var db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final raw = sqlite3.open(file.path);
    raw
      ..execute('DROP INDEX week_habits_by_week')
      ..execute('ALTER TABLE weeks DROP COLUMN setup_done_at')
      ..execute('ALTER TABLE days DROP COLUMN field_stamps')
      ..execute('ALTER TABLE outbox DROP COLUMN version')
      ..execute('ALTER TABLE drive_files DROP COLUMN content')
      ..execute(
        "INSERT INTO weeks (id, updated_at, device_id, iso_week, top3) "
        "VALUES ('w1', 'stamp', 'mac', '2026-W49', '[{\"text\":\"Keep me\"}]')",
      )
      ..userVersion = 1;
    raw.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final row = await db.select(db.weeks).getSingle();
    expect(row.top3, contains('Keep me'));
    expect(row.setupDoneAt, isNull);
    final index = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE name = 'week_habits_by_week'",
        )
        .get();
    expect(index, hasLength(1));
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), db.schemaVersion);
  });

  test('v2 → v3 adds the sync columns and keeps rows', () async {
    var db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final raw = sqlite3.open(file.path);
    raw
      ..execute('ALTER TABLE days DROP COLUMN field_stamps')
      ..execute('ALTER TABLE outbox DROP COLUMN version')
      ..execute('ALTER TABLE drive_files DROP COLUMN content')
      ..execute(
        "INSERT INTO days (id, updated_at, device_id, date, mood) "
        "VALUES ('d1', 's', 'mac', '2026-12-03', 4)",
      )
      ..execute(
        "INSERT INTO outbox (file_path, enqueued_at, attempts) "
        "VALUES ('2026/days/2026-12-03.json', 0, 0)",
      )
      ..userVersion = 2;
    raw.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final day = await db.select(db.days).getSingle();
    expect(day.mood, 4);
    expect(day.fieldStamps, isNull);
    expect((await db.select(db.outbox).getSingle()).version, 0);
    expect(await db.select(db.driveFiles).get(), isEmpty);
  });
}
