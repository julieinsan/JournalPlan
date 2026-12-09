import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/data/models/week_plan.dart';
import 'package:journalplan/data/repositories/habit_repository.dart';
import 'package:journalplan/data/repositories/journal_repository.dart';
import 'package:journalplan/sync/drive/drive_gateway.dart';
import 'package:journalplan/sync/drive/fake_drive_gateway.dart';
import 'package:journalplan/sync/engine/sync_engine.dart';
import 'package:journalplan/sync/paths.dart';

import '../../support/sync_sim.dart';

const d1 = '2026-12-03';
const d2 = '2026-12-04';

void main() {
  late FakeDriveGateway drive;
  late SimClock clock;
  late SimDevice mac, phone;

  setUp(() {
    drive = FakeDriveGateway();
    clock = SimClock(DateTime(2026, 12, 3, 9));
    mac = SimDevice('mac-0001', drive, clock);
    phone = SimDevice('android-0002', drive.peer(), clock);
  });
  tearDown(() async {
    await mac.close();
    await phone.close();
  });

  /// Lets the shared clock move on a little between edits.
  void tick([int ms = 10]) => clock.advance(Duration(milliseconds: ms));

  Future<void> syncAll() async {
    for (var i = 0; i < 2; i++) {
      await mac.sync();
      await phone.sync();
    }
  }

  Future<void> expectSame() async {
    expect(await phone.dump(), await mac.dump());
    expect(await mac.outboxSize(), 0);
    expect(await phone.outboxSize(), 0);
  }

  group('basic flow', () {
    test('a to-do added on the Mac reaches the phone', () async {
      await mac.todos.add(d1, 'Buy stamps');
      await mac.sync();
      expect(await mac.outboxSize(), 0);
      expect(drive.readText(dayFilePath(d1)), contains('Buy stamps'));

      await phone.sync();
      final rows = await phone.todos.watchDay(d1).first;
      expect(rows.single.body, 'Buy stamps');
      await expectSame();
    });

    test('first pull walks the whole folder', () async {
      await mac.todos.add(d1, 'One');
      await mac.journal.save(d2, 'Dear diary');
      final h = (await mac.habits.add('Read'))!;
      await mac.habits.tap(h.id, d1);
      await mac.weeks.saveSetup(
        '2026-W49',
        habitIds: [h.id],
        priorities: const [Priority('Ship sync')],
      );
      await mac.sync();

      final report = await phone.sync();
      expect(report.downloaded, 4); // settings, day d1, journal d2, week
      expect(await phone.journal.body(d2), 'Dear diary');
      expect(await phone.habits.countOn(h.id, d1), 1);
      expect(await phone.weeks.watchPriorities('2026-W49').first, const [
        Priority('Ship sync'),
      ]);
      await expectSame();
    });

    test(
      'a second sync with nothing new uploads and downloads nothing',
      () async {
        await mac.todos.add(d1, 'One');
        await syncAll();
        final calls = drive.callCount;
        final r = await mac.sync();
        expect(r.uploaded, 0);
        expect(r.downloaded, 0);
        expect(drive.callCount - calls, lessThanOrEqualTo(2)); // changes page
      },
    );

    test('own uploads are not downloaded again', () async {
      await mac.todos.add(d1, 'One');
      await mac.sync();
      final r = await mac.sync();
      expect(r.downloaded, 0);
    });
  });

  group('merge rules', () {
    test('different to-dos on the same day both survive', () async {
      await mac.todos.add(d1, 'From the Mac');
      await phone.todos.add(d1, 'From the phone');
      await syncAll();
      final texts = (await mac.todos.watchDay(d1).first).map((t) => t.body);
      expect(texts, containsAll(['From the Mac', 'From the phone']));
      await expectSame();
    });

    test('the same to-do edited on both: the later edit wins', () async {
      final t = (await mac.todos.add(d1, 'Draft'))!;
      await syncAll();
      tick();
      await mac.todos.editText(t.id, 'Mac text');
      tick();
      await phone.todos.editText(t.id, 'Phone text');
      await syncAll();
      expect((await mac.todos.byId(t.id))!.body, 'Phone text');
      await expectSame();
    });

    test('a delete beats an older edit, a newer edit beats a delete', () async {
      final a = (await mac.todos.add(d1, 'A'))!;
      final b = (await mac.todos.add(d1, 'B'))!;
      await syncAll();
      tick();
      await phone.todos.editText(a.id, 'A edited');
      tick();
      await mac.todos.delete(a.id); // newer: wins
      await mac.todos.delete(b.id);
      tick();
      await phone.todos.editText(b.id, 'B edited'); // newer: wins
      await syncAll();
      expect((await phone.todos.byId(a.id))!.deletedAt, isNotNull);
      final bRow = (await mac.todos.byId(b.id))!;
      expect(bRow.deletedAt, isNull);
      expect(bRow.body, 'B edited');
      await expectSame();
    });

    test('mood on the phone and gratitude on the Mac both survive', () async {
      await phone.days.setMood(d1, 4);
      tick();
      await mac.days.setGratitude(d1, 'Sunny walk');
      await syncAll();
      final day = (await mac.days.day(d1))!;
      expect(day.mood, 4);
      expect(day.gratitude, 'Sunny walk');
      await expectSame();
    });

    test('habit checked on both devices counts once', () async {
      final h = (await mac.habits.add('Stretch'))!;
      await syncAll();
      await mac.habits.tap(h.id, d1);
      tick();
      await phone.habits.tap(h.id, d1);
      await syncAll();
      expect(await mac.habits.countOn(h.id, d1), 1);
      expect(
        HabitRepository.checkId(h.id, d1),
        (await mac.db.select(mac.db.habitChecks).getSingle()).id,
      );
      await expectSame();
    });

    test('a carried to-do leaves its old day file', () async {
      await mac.todos.add(d1, 'Carry me');
      await syncAll();
      clock.advance(const Duration(days: 1));
      expect(await mac.todos.carryOver(), 1);
      await syncAll();
      expect(drive.readText(dayFilePath(d1)), isNot(contains('Carry me')));
      expect(drive.readText(dayFilePath(d2)), contains('Carry me'));
      expect((await phone.todos.watchDay(d2).first).single.carriedFrom, d1);
      await expectSame();
    });

    test('clocks 2 minutes apart: the edit made later still wins', () async {
      mac.skew = const Duration(minutes: 2); // Mac runs fast
      final t = (await mac.todos.add(d1, 'Mac first'))!;
      await syncAll();
      tick(1000); // a second later in real time; phone's wall clock is behind
      await phone.todos.editText(t.id, 'Phone later');
      await syncAll();
      expect((await mac.todos.byId(t.id))!.body, 'Phone later');
      await expectSame();
    });
  });

  group('journal', () {
    test('an edit after seeing the other device needs no conflict', () async {
      await mac.journal.save(d1, 'Morning');
      await syncAll();
      tick();
      await phone.journal.save(d1, 'Morning, and evening');
      await syncAll();
      expect(await mac.journal.body(d1), 'Morning, and evening');
      expect(await mac.journal.watchConflicts(d1).first, isEmpty);
      await expectSame();
    });

    test('edited on both since the last sync: both versions kept', () async {
      await mac.journal.save(d1, 'Shared start');
      await syncAll();
      tick();
      await mac.journal.save(d1, 'Mac version');
      tick();
      await phone.journal.save(d1, 'Phone version');
      await syncAll();

      // The later edit stays the entry; the other is a copy, on both.
      expect(await mac.journal.body(d1), 'Phone version');
      final copies = await mac.journal.watchConflicts(d1).first;
      expect(copies.single.bodyMarkdown, 'Mac version');
      expect(copies.single.deviceId, 'mac-0001');
      expect(await phone.journal.watchConflicts(d1).first, hasLength(1));
      expect(
        drive.readText(journalConflictFilePath(d1, copies.single.id)),
        contains('Mac version'),
      );
      await expectSame();

      // Resolving on the phone clears the banner everywhere.
      await phone.journal.resolveConflict(
        d1,
        copyId: copies.single.id,
        body: 'Phone version\n\nMac version',
      );
      await syncAll();
      expect(await mac.journal.watchConflicts(d1).first, isEmpty);
      expect(await mac.journal.body(d1), 'Phone version\n\nMac version');
      await expectSame();
    });

    test('written on both before the first sync: both kept', () async {
      await mac.journal.save(d1, 'Mac only');
      tick();
      await phone.journal.save(d1, 'Phone only');
      await syncAll();
      expect(await mac.journal.body(d1), 'Phone only');
      expect(
        (await mac.journal.watchConflicts(d1).first).single.bodyMarkdown,
        'Mac only',
      );
      await expectSame();
    });

    test('cleared on one, edited on the other: the text is kept', () async {
      await mac.journal.save(d1, 'Start');
      await syncAll();
      tick();
      await phone.journal.save(d1, 'Start, more');
      tick();
      await mac.journal.save(d1, ''); // later: wins
      await syncAll();
      expect(await mac.journal.body(d1), '');
      expect(
        (await mac.journal.watchConflicts(d1).first).single.bodyMarkdown,
        'Start, more',
      );
      await expectSame();
    });

    test('the editor\'s save over a synced change keeps that change', () async {
      final base = await mac.journal.save(d1, 'Typed on Mac');
      await syncAll();
      tick();
      await phone.journal.save(d1, 'Phone added a line');
      await syncAll(); // arrives on the Mac while its editor holds old text
      tick();
      await mac.journal.save(d1, 'Typed on Mac, more', basedOn: base);
      await syncAll();
      expect(await mac.journal.body(d1), 'Typed on Mac, more');
      expect(
        (await phone.journal.watchConflicts(d1).first).single.bodyMarkdown,
        'Phone added a line',
      );
      await expectSame();
    });
  });

  group('faults', () {
    test('an upload that fails is retried on the next sync', () async {
      await mac.todos.add(d1, 'Keep me');
      drive.faultBefore = (op) =>
          op == 'upload' ? const SocketException('offline') : null;
      await expectLater(mac.sync(), throwsA(isA<SocketException>()));
      expect(await mac.outboxSize(), 1);
      final row = await mac.db.select(mac.db.outbox).getSingle();
      expect(row.attempts, 1);
      expect(row.lastError, contains('offline'));

      drive.faultBefore = null;
      await mac.sync();
      expect(await mac.outboxSize(), 0);
      await phone.sync();
      await expectSame();
    });

    test(
      'app killed between upload and record: no duplicate, no loss',
      () async {
        await mac.todos.add(d1, 'Once');
        await mac.journal.save(d1, 'Words');
        var killed = 0;
        drive.faultAfterWrite = (op) =>
            killed++ < 2 ? StateError('killed') : null;
        await expectLater(mac.sync(), throwsStateError);
        expect(await mac.outboxSize(), 2); // nothing recorded
        drive.faultAfterWrite = null;

        await mac.sync();
        expect(await mac.outboxSize(), 0);
        expect(drive.countNamed('$d1.json'), 1);
        expect(drive.countNamed('$d1.md'), 1);
        await phone.sync();
        await expectSame();
      },
    );

    test('network drops mid-pull: the next pull picks up the rest', () async {
      for (var i = 0; i < 8; i++) {
        await mac.todos.add('2026-12-${(10 + i)}', 'Day $i');
      }
      await mac.sync(); // 8 files, folders: several change pages
      await phone.sync(); // phone has a token now
      for (var i = 0; i < 8; i++) {
        await mac.todos.add('2026-12-${(10 + i)}', 'More $i');
      }
      await mac.sync();

      var pages = 0;
      phone.drive.faultBefore = (op) => op == 'changes' && ++pages == 2
          ? const SocketException('drop')
          : null;
      await expectLater(phone.sync(), throwsA(isA<SocketException>()));
      phone.drive.faultBefore = null;
      await phone.sync();
      await expectSame();
    });

    test('an edit made during an upload stays queued', () async {
      final t = (await mac.todos.add(d1, 'First'))!;
      var once = true;
      drive.beforeUpload = () async {
        if (!once) return;
        once = false;
        await mac.todos.editText(t.id, 'Edited mid-upload');
      };
      await mac.sync();
      drive.beforeUpload = null;
      expect(await mac.outboxSize(), 1);
      await mac.sync();
      expect(drive.readText(dayFilePath(d1)), contains('Edited mid-upload'));
    });

    test('a device offline for 3 days catches up both ways', () async {
      final t = (await mac.todos.add(d1, 'Shared'))!;
      await syncAll();
      phone.drive.faultBefore = (_) => const SocketException('airplane');
      for (var day = 0; day < 3; day++) {
        clock.advance(const Duration(days: 1));
        await phone.todos.add(d2, 'Offline $day');
        await mac.todos.add(d2, 'Mac $day');
        await expectLater(phone.sync(), throwsA(isA<SocketException>()));
        await mac.sync();
      }
      tick();
      await phone.todos.editText(t.id, 'Phone edit while away');
      phone.drive.faultBefore = null;
      await syncAll();
      expect((await mac.todos.watchDay(d2).first).length, 6);
      expect((await mac.todos.byId(t.id))!.body, 'Phone edit while away');
      await expectSame();
    });

    test('two devices creating the same file at once still converge', () async {
      // Both upload before either has pulled: Drive gets the same name twice.
      await mac.todos.add(d1, 'Mac');
      await phone.todos.add(d1, 'Phone');
      await mac.engine.push();
      await phone.engine.push();
      await syncAll();
      await syncAll();
      expect(
        (await mac.todos.watchDay(d1).first).map((t) => t.body),
        containsAll(['Mac', 'Phone']),
      );
      await expectSame();
    });
  });

  group('files', () {
    test('keys from a newer format survive a rewrite', () async {
      final t = (await mac.todos.add(d1, 'Old build'))!;
      await mac.sync();
      // A newer build adds a field to the to-do and a new collection.
      final json =
          jsonDecode(drive.readText(dayFilePath(d1))!) as Map<String, Object?>;
      final items = json['items']! as Map<String, Object?>;
      final todo = (items['todos']! as List).single as Map<String, Object?>;
      todo['priority'] = 'high';
      todo['updatedAt'] = '2026-12-03T09:00:01.000Z-0000-newer-1';
      items['stickers'] = [
        {'id': 's1', 'updatedAt': '2026-12-03T09:00:01.000Z-0000-newer-1'},
      ];
      json['version'] = 2;
      json['mystery'] = true;
      await phone.drive.writeText(dayFilePath(d1), jsonEncode(json));

      await mac.sync();
      tick(5000);
      await mac.todos.editText(t.id, 'Old build edits it');
      await mac.sync();

      final out = jsonDecode(drive.readText(dayFilePath(d1))!) as Map;
      final outTodo = (out['items']['todos'] as List).single as Map;
      expect(outTodo['text'], 'Old build edits it');
      expect(outTodo['priority'], 'high');
      expect(out['items']['stickers'], hasLength(1));
      expect(out['version'], 2);
      expect(out['mystery'], true);
    });

    test('files of the same name in another folder are ignored', () async {
      await phone.sync(); // token
      // Same account, other root folder.
      final testRoot = drive.peerWithRoot('JournalPlan-test');
      await testRoot.writeText(
        dayFilePath(d1),
        '{"format":"journalplan.day","version":1,"date":"$d1","items":'
        '{"todos":[{"id":"x","text":"Test data","done":false,'
        '"updatedAt":"2026-12-03T09:00:00.000Z-0000-t","deviceId":"t"}]}}',
      );
      await phone.sync();
      expect(await phone.todos.watchDay(d1).first, isEmpty);
    });

    test('a broken file is reported, not fatal', () async {
      await mac.todos.add(d2, 'Fine');
      await mac.sync();
      await phone.sync();
      await mac.drive.writeText(dayFilePath(d1), '{ not json');
      final r = await phone.sync();
      expect(r.problems.single.path, dayFilePath(d1));
      expect((await phone.todos.watchDay(d2).first).single.body, 'Fine');
    });

    test('a journal copy and its entry are separate files', () {
      final id = JournalRepository.copyId(
        JournalRepository.entryId(d1),
        'stamp',
      );
      final p = SyncPath.parse(journalConflictFilePath(d1, id))!;
      expect(p.kind, SyncFileKind.journalConflict);
      expect(p.key, d1);
    });

    test('sign-in errors stop the sync', () async {
      await mac.todos.add(d1, 'x');
      drive.faultBefore = (op) =>
          op == 'upload' ? const DriveAuthException('401') : null;
      await expectLater(mac.sync(), throwsA(isA<DriveAuthException>()));
    });

    test('lastSyncAt is recorded', () async {
      await mac.sync();
      final row = await (mac.db.select(
        mac.db.syncState,
      )..where((s) => s.key.equals(SyncStateKeys.lastSyncAt))).getSingle();
      expect(DateTime.parse(row.value), isNotNull);
    });
  });
}
