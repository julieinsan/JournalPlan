import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/data/db/database.dart';

/// Opens the schema in memory and writes/reads one row in every table.
void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  const hlc = '2026-12-03T10:00:00.000Z-0000-mac-1a2b';
  const dev = 'mac-1a2b';

  test('schema version is 3', () {
    expect(db.schemaVersion, 3);
  });

  test('habits', () async {
    await db
        .into(db.habits)
        .insert(
          HabitsCompanion.insert(
            id: 'h1',
            updatedAt: hlc,
            deviceId: dev,
            name: 'Walk',
          ),
        );
    final row = await db.select(db.habits).getSingle();
    expect(row.name, 'Walk');
    expect(row.daysOfWeek, 0x7F);
    expect(row.targetCount, 1);
    expect(row.archived, isFalse);
    expect(row.deletedAt, isNull);
  });

  test('weeks (isoWeek unique)', () async {
    await db
        .into(db.weeks)
        .insert(
          WeeksCompanion.insert(
            id: 'w1',
            updatedAt: hlc,
            deviceId: dev,
            isoWeek: '2026-W49',
          ),
        );
    final row = await db.select(db.weeks).getSingle();
    expect(row.top3, '[]');
    expect(row.reviewAnswers, '{}');
    expect(
      () => db
          .into(db.weeks)
          .insert(
            WeeksCompanion.insert(
              id: 'w2',
              updatedAt: hlc,
              deviceId: dev,
              isoWeek: '2026-W49',
            ),
          ),
      throwsA(isA<SqliteException>()),
    );
  });

  test('week_habits', () async {
    await db
        .into(db.weekHabits)
        .insert(
          WeekHabitsCompanion.insert(
            id: 'wh1',
            updatedAt: hlc,
            deviceId: dev,
            isoWeek: '2026-W49',
            habitId: 'h1',
          ),
        );
    expect((await db.select(db.weekHabits).getSingle()).habitId, 'h1');
  });

  test('days', () async {
    await db
        .into(db.days)
        .insert(
          DaysCompanion.insert(
            id: 'd1',
            updatedAt: hlc,
            deviceId: dev,
            date: '2026-12-03',
            mood: const Value(4),
          ),
        );
    final row = await db.select(db.days).getSingle();
    expect(row.mood, 4);
    expect(row.promptStatus, 'none');
    expect(row.rerollUsed, isFalse);
  });

  test('todos', () async {
    await db
        .into(db.todos)
        .insert(
          TodosCompanion.insert(
            id: 't1',
            updatedAt: hlc,
            deviceId: dev,
            date: '2026-12-03',
            body: 'Call mum',
          ),
        );
    final row = await db.select(db.todos).getSingle();
    expect(row.body, 'Call mum');
    expect(row.done, isFalse);
    expect(row.carriedFrom, isNull);
  });

  test('habit_checks', () async {
    await db
        .into(db.habitChecks)
        .insert(
          HabitChecksCompanion.insert(
            id: 'c1',
            updatedAt: hlc,
            deviceId: dev,
            date: '2026-12-03',
            habitId: 'h1',
          ),
        );
    expect((await db.select(db.habitChecks).getSingle()).count, 1);
  });

  test('journal_entries', () async {
    await db
        .into(db.journalEntries)
        .insert(
          JournalEntriesCompanion.insert(
            id: 'j1',
            updatedAt: hlc,
            deviceId: dev,
            date: '2026-12-03',
            bodyMarkdown: const Value('# Hello\n\nA good day.'),
          ),
        );
    expect(
      (await db.select(db.journalEntries).getSingle()).bodyMarkdown,
      contains('A good day'),
    );
  });

  test('audio_clips', () async {
    await db
        .into(db.audioClips)
        .insert(
          AudioClipsCompanion.insert(
            id: 'a1',
            updatedAt: hlc,
            deviceId: dev,
            date: '2026-12-03',
            path: 'media/audio/a1.m4a',
            durationMs: 4200,
          ),
        );
    final row = await db.select(db.audioClips).getSingle();
    expect(row.durationMs, 4200);
    expect(row.transcriptSource, 'live');
    expect(row.editedByUser, isFalse);
  });

  test('settings', () async {
    await db
        .into(db.settings)
        .insert(SettingsCompanion.insert(key: 'chime', value: 'true'));
    expect((await db.select(db.settings).getSingle()).value, 'true');
  });

  test('outbox (filePath unique)', () async {
    final now = DateTime(2026, 12, 3, 10);
    await db
        .into(db.outbox)
        .insert(
          OutboxCompanion.insert(
            filePath: 'days/2026-12-03.json',
            enqueuedAt: now,
          ),
        );
    final row = await db.select(db.outbox).getSingle();
    expect(row.attempts, 0);
    expect(row.enqueuedAt, now);
    expect(
      () => db
          .into(db.outbox)
          .insert(
            OutboxCompanion.insert(
              filePath: 'days/2026-12-03.json',
              enqueuedAt: now,
            ),
          ),
      throwsA(isA<SqliteException>()),
    );
  });

  test('sync_state', () async {
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'pageToken', value: '42'));
    expect((await db.select(db.syncState).getSingle()).value, '42');
  });

  test('drive_files', () async {
    await db
        .into(db.driveFiles)
        .insert(
          DriveFilesCompanion.insert(
            path: 'days/2026-12-03.json',
            driveFileId: 'abc',
          ),
        );
    expect((await db.select(db.driveFiles).getSingle()).driveFileId, 'abc');
  });

  test('tombstone round-trips', () async {
    final deleted = DateTime(2026, 12, 3, 11);
    await db
        .into(db.todos)
        .insert(
          TodosCompanion.insert(
            id: 't2',
            updatedAt: hlc,
            deviceId: dev,
            date: '2026-12-03',
            body: 'gone',
            deletedAt: Value(deleted),
          ),
        );
    expect((await db.select(db.todos).getSingle()).deletedAt, deleted);
  });
}
