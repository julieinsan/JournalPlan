import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/models/field_stamps.dart';
import 'package:journalplan/data/repositories/day_repository.dart';
import 'package:journalplan/data/repositories/journal_repository.dart';

import '../../support/test_db.dart';

void main() {
  late AppDatabase db;
  late JournalRepository journal;
  late DayRepository days;
  final now = DateTime(2026, 12, 3, 21);
  const day = '2026-12-03';

  setUp(() {
    db = testDatabase();
    final hlc = Hlc('mac-test', now: () => now);
    journal = JournalRepository(db, hlc, now: () => now);
    days = DayRepository(db, hlc, now: () => now);
  });
  tearDown(() => db.close());

  Future<Set<String>> outbox() async => {
    for (final r in await db.select(db.outbox).get()) r.filePath,
  };
  Future<List<JournalEntry>> rows() => db.select(db.journalEntries).get();

  group('journal', () {
    test('an empty day has no row, empty text and no outbox entry', () async {
      expect(await journal.body(day), '');
      expect(await journal.watchEntry(day).first, isNull);
      await journal.save(day, '');
      await journal.save(day, '  \n\t\n');
      expect(await rows(), isEmpty);
      expect(await outbox(), isEmpty);
    });

    test('first save creates the entry with the date-derived id', () async {
      await journal.save(day, 'Rode to the lake.');
      final e = (await journal.watchEntry(day).first)!;
      expect(e.id, JournalRepository.entryId(day));
      expect(e.date, day);
      expect(e.bodyMarkdown, 'Rode to the lake.');
      expect(e.deviceId, 'mac-test');
      expect(Hlc.parse(e.updatedAt), isNotNull);
      expect(await outbox(), {'2026/journal/2026-12-03.md'});
    });

    test('the id is the same on every device and differs per day', () {
      expect(
        JournalRepository.entryId(day),
        JournalRepository.entryId('2026-12-03'),
      );
      expect(
        JournalRepository.entryId(day),
        isNot(JournalRepository.entryId('2026-12-04')),
      );
    });

    test('the body is stored as typed, not trimmed', () async {
      const body = '  # Title\n\n- one  \n- two\n\n';
      await journal.save(day, body);
      expect(await journal.body(day), body);
    });

    test('edits restamp; unchanged text writes nothing', () async {
      await journal.save(day, 'One');
      final first = (await rows()).single;
      await journal.save(day, 'One');
      expect((await rows()).single.updatedAt, first.updatedAt);
      await journal.save(day, 'One, two');
      final second = (await rows()).single;
      expect(second.bodyMarkdown, 'One, two');
      expect(second.updatedAt.compareTo(first.updatedAt), greaterThan(0));
    });

    test('clearing tombstones the entry; writing again revives it', () async {
      await journal.save(day, 'Draft');
      await db.delete(db.outbox).go();

      await journal.save(day, ' \n ');
      final gone = (await rows()).single;
      expect(gone.deletedAt, isNotNull);
      expect(gone.bodyMarkdown, '');
      expect(await journal.body(day), '');
      expect(await journal.watchEntry(day).first, isNull);
      expect(await outbox(), {'2026/journal/2026-12-03.md'});

      await journal.save(day, 'Second thoughts');
      final back = (await rows()).single;
      expect(back.id, gone.id);
      expect(back.deletedAt, isNull);
      expect(back.bodyMarkdown, 'Second thoughts');
    });

    test('save returns the stamp the editor now stands on', () async {
      final first = await journal.save(day, 'One');
      expect(first, (await journal.entryRow(day))!.updatedAt);
      expect(await journal.save(day, 'One'), first, reason: 'unchanged');
      expect(await journal.save('2026-12-04', ''), isNull, reason: 'no entry');
    });

    test(
      'saving over a version the editor never saw keeps that version',
      () async {
        final base = await journal.save(day, 'Mine');
        // Sync replaces the entry while the editor still shows "Mine".
        await (db.update(
          db.journalEntries,
        )..where((e) => e.id.equals(JournalRepository.entryId(day)))).write(
          const JournalEntriesCompanion(
            bodyMarkdown: Value('From the iPad'),
            updatedAt: Value('2026-12-03T21:00:00.500Z-0000-ipad-1'),
            deviceId: Value('ipad-1'),
          ),
        );
        await journal.save(day, 'Mine, more', basedOn: base);
        expect(await journal.body(day), 'Mine, more');
        final copies = await journal.watchConflicts(day).first;
        expect(copies.single.bodyMarkdown, 'From the iPad');
        expect(copies.single.deviceId, 'ipad-1');
        expect(await outbox(), contains(journalPathOf(copies.single)));

        // Settling it in the merge view tombstones the copy.
        await journal.resolveConflict(
          day,
          copyId: copies.single.id,
          body: 'Mine, more\nFrom the iPad',
        );
        expect(await journal.watchConflicts(day).first, isEmpty);
        expect(await journal.body(day), 'Mine, more\nFrom the iPad');
      },
    );

    test('days are independent; the year folder follows the date', () async {
      await journal.save('2026-12-31', 'Last of the year');
      await journal.save('2027-01-01', 'First of the next');
      expect(await journal.body('2026-12-31'), 'Last of the year');
      expect(await journal.body('2027-01-01'), 'First of the next');
      expect(await outbox(), {
        '2026/journal/2026-12-31.md',
        '2027/journal/2027-01-01.md',
      });
    });
  });

  group('mood and gratitude', () {
    test('an empty day has no row', () async {
      expect(await days.day(day), isNull);
      await days.setMood(day, null);
      await days.setGratitude(day, '   ');
      expect(await db.select(db.days).get(), isEmpty);
      expect(await outbox(), isEmpty);
    });

    test('mood is set, changed and cleared on one row', () async {
      await days.setMood(day, 4);
      final row = (await days.day(day))!;
      expect(row.id, DayRepository.dayId(day));
      expect(row.mood, 4);
      expect(await outbox(), {'2026/days/2026-12-03.json'});

      await days.setMood(day, 2);
      expect((await days.day(day))!.mood, 2);
      await days.setMood(day, null);
      expect((await days.day(day))!.mood, isNull);
      expect(await db.select(db.days).get(), hasLength(1));
    });

    test('mood outside 1–5 is refused', () async {
      expect(() => days.setMood(day, 0), throwsArgumentError);
      expect(() => days.setMood(day, 6), throwsArgumentError);
      expect(await days.day(day), isNull);
    });

    test('gratitude is one trimmed line; blank clears it', () async {
      await days.setGratitude(day, '  Ana’s soup\n\nand  the sun  ');
      expect((await days.day(day))!.gratitude, 'Ana’s soup and  the sun');
      await days.setGratitude(day, '');
      expect((await days.day(day))!.gratitude, isNull);
    });

    test('mood and gratitude share the row and keep each other', () async {
      await days.setMood(day, 5);
      await days.setGratitude(day, 'Rain');
      final row = (await days.day(day))!;
      expect(row.mood, 5);
      expect(row.gratitude, 'Rain');
    });

    test('each field keeps its own stamp', () async {
      await days.setMood(day, 5);
      final afterMood = (await days.day(day))!;
      await days.setGratitude(day, 'Rain');
      final row = (await days.day(day))!;
      final stamps = dayFieldStamps(row);
      expect(stamps['mood'], afterMood.updatedAt);
      expect(stamps['gratitude'], row.updatedAt);
      expect(stamps['gratitude']!.compareTo(stamps['mood']!), greaterThan(0));
    });

    test('rows from before field stamps count as stamped by updatedAt', () {
      final legacy = Day(
        id: 'd',
        updatedAt: 'S',
        deviceId: 'mac',
        date: day,
        mood: 3,
        promptStatus: 'none',
        rerollUsed: false,
      );
      expect(dayFieldStamps(legacy), {'mood': 'S'});
    });

    test('unchanged values write nothing', () async {
      await days.setMood(day, 3);
      final stamp = (await days.day(day))!.updatedAt;
      await days.setMood(day, 3);
      await days.setGratitude(day, null);
      expect((await days.day(day))!.updatedAt, stamp);
    });
  });

  test('everything survives closing and reopening the database file', () async {
    final dir = await Directory.systemTemp.createTemp('journalplan-test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/journalplan.sqlite');

    AppDatabase open() => AppDatabase(NativeDatabase(file));
    var disk = open();
    var hlc = Hlc('phone-test', now: () => now);
    await JournalRepository(disk, hlc, now: () => now).save(day, 'Kept ✍️\n');
    await DayRepository(disk, hlc, now: () => now).setMood(day, 4);
    await DayRepository(disk, hlc, now: () => now).setGratitude(day, 'Tea');
    await disk.close();

    disk = open();
    addTearDown(disk.close);
    hlc = Hlc('phone-test', now: () => now);
    expect(await JournalRepository(disk, hlc).body(day), 'Kept ✍️\n');
    final row = (await DayRepository(disk, hlc).day(day))!;
    expect(row.mood, 4);
    expect(row.gratitude, 'Tea');
  });
}
