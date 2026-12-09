// Randomized convergence test (BUILD-PLAN M1.6): random edits on three
// simulated devices, synced in random order with random faults, must end
// in the same state everywhere and lose nothing.
//
//   flutter test test/sync/engine/sync_property_test.dart                  100 runs
//   flutter test test/sync/engine/sync_property_test.dart \
//     --dart-define=SYNC_RUNS=1000                                          the M1.6 bar
//   … --dart-define=SYNC_SEED=1234                                          replay one run
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/data/models/week_plan.dart';
import 'package:journalplan/sync/drive/drive_gateway.dart';
import 'package:journalplan/sync/drive/fake_drive_gateway.dart';

import '../../support/sync_sim.dart';

const _runs = int.fromEnvironment('SYNC_RUNS', defaultValue: 100);
const _seed = int.fromEnvironment('SYNC_SEED', defaultValue: -1);

const _dates = ['2026-12-01', '2026-12-02', '2026-12-03'];
const _words = ['tea', 'walk', 'write', 'call Ana', 'read', 'plan', ''];

/// One journal save, to check afterwards that no unseen text was lost.
class _Save {
  _Save(this.date, this.parent, this.stamp, this.body);
  final String date;
  final String? parent; // stamp of the version the save replaced
  final String stamp;
  final String body;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final seeds = _seed >= 0 ? [_seed] : List.generate(_runs, (i) => 1000 + i);

  test('$_runs random runs converge without losing edits', () async {
    for (final seed in seeds) {
      await _run(seed);
    }
  }, timeout: const Timeout(Duration(minutes: 30)));
}

Future<void> _run(int seed) async {
  final rnd = Random(seed);
  final drive = FakeDriveGateway();
  final clock = SimClock(DateTime(2026, 12, 3, 8));
  final devices = [
    SimDevice('mac-0001', drive, clock),
    SimDevice('ipad-0002', drive.peer(), clock),
    SimDevice('android-0003', drive.peer(), clock),
  ];
  // Clocks up to 2 minutes apart.
  for (final d in devices) {
    d.skew = Duration(seconds: rnd.nextInt(241) - 120);
  }
  final todoIds = <String>{};
  final saves = <_Save>[];

  T pick<T>(List<T> l) => l[rnd.nextInt(l.length)];
  String words() =>
      List.generate(1 + rnd.nextInt(3), (_) => pick(_words)).join(' ').trim();

  Future<void> edit(SimDevice d) async {
    final date = pick(_dates);
    switch (rnd.nextInt(12)) {
      case 0 || 1:
        final t = await d.todos.add(date, words().isEmpty ? 'x' : words());
        if (t != null) todoIds.add(t.id);
      case 2:
        final all = await d.db.select(d.db.todos).get();
        if (all.isNotEmpty) {
          await d.todos.editText(pick(all).id, 'e ${words()}');
        }
      case 3:
        final all = await d.db.select(d.db.todos).get();
        if (all.isNotEmpty) {
          final t = pick(all);
          await d.todos.setDone(t.id, done: !t.done);
        }
      case 4:
        final all = await d.db.select(d.db.todos).get();
        if (all.isNotEmpty) {
          final t = pick(all);
          t.deletedAt == null
              ? await d.todos.delete(t.id)
              : await d.todos.restore(t.id);
        }
      case 5:
        await d.todos.carryOver();
      case 6:
        if (rnd.nextBool()) {
          await d.habits.add('h ${words()}');
        } else {
          final hs = await d.db.select(d.db.habits).get();
          if (hs.isNotEmpty) {
            final h = pick(hs);
            switch (rnd.nextInt(3)) {
              case 0:
                await d.habits.edit(h.id, name: 'r ${words()}');
              case 1:
                h.archived
                    ? await d.habits.unarchive(h.id)
                    : await d.habits.archive(h.id);
              default:
                await d.habits.delete(h.id);
            }
          }
        }
      case 7:
        final hs = await d.db.select(d.db.habits).get();
        if (hs.isNotEmpty) await d.habits.tap(pick(hs).id, date);
      case 8:
        rnd.nextBool()
            ? await d.days.setMood(
                date,
                rnd.nextBool() ? null : 1 + rnd.nextInt(5),
              )
            : await d.days.setGratitude(date, words());
      case 9 || 10:
        final before = await d.journal.entryRow(date);
        final body = rnd.nextInt(6) == 0 ? '' : '${d.name}: ${words()}';
        final after = await d.journal.save(date, body);
        if (after != null && after != before?.updatedAt) {
          saves.add(_Save(date, before?.updatedAt, after, body));
        }
      default:
        final hs = await d.db.select(d.db.habits).get();
        await d.weeks.saveSetup(
          '2026-W49',
          habitIds: [
            for (final h in hs)
              if (rnd.nextBool()) h.id,
          ],
          priorities: [Priority(words())],
        );
    }
  }

  Future<void> sync(SimDevice d, {required bool faults}) async {
    final g = d.drive;
    if (faults && rnd.nextInt(3) == 0) {
      final failOp = pick(['upload', 'download', 'changes', 'find', 'list']);
      final p = 0.2 + rnd.nextDouble() * 0.5;
      g.faultBefore = (op) => op == failOp && rnd.nextDouble() < p
          ? const SocketException('injected')
          : null;
    }
    if (faults && rnd.nextInt(4) == 0) {
      g.faultAfterWrite = (_) =>
          rnd.nextDouble() < 0.4 ? StateError('killed after write') : null;
    }
    try {
      await d.sync();
    } on SocketException {
      // offline this time
    } on StateError {
      // "killed"
    } on DriveNotFoundException {
      // raced with nothing here, but tolerated like a real hiccup
    } finally {
      g.faultBefore = null;
      g.faultAfterWrite = null;
    }
  }

  try {
    final steps = 20 + rnd.nextInt(40);
    for (var i = 0; i < steps; i++) {
      clock.advance(Duration(milliseconds: 1 + rnd.nextInt(5000)));
      if (rnd.nextInt(40) == 0) clock.advance(const Duration(days: 1));
      final d = pick(devices);
      if (rnd.nextInt(3) == 0) {
        await sync(d, faults: true);
      } else {
        await edit(d);
      }
    }

    // Everyone back online until nothing moves.
    var settled = false;
    for (var round = 0; round < 8 && !settled; round++) {
      var moved = 0;
      for (final d in devices) {
        clock.advance(const Duration(seconds: 1));
        final r = await d.sync();
        moved += r.uploaded + r.downloaded;
      }
      var queued = 0;
      for (final d in devices) {
        queued += await d.outboxSize();
      }
      settled = moved == 0 && queued == 0;
    }
    expect(settled, isTrue, reason: 'seed $seed did not settle');

    // Same state everywhere.
    final first = await devices.first.dump();
    for (final d in devices.skip(1)) {
      expect(await d.dump(), first, reason: 'seed $seed: ${d.name} differs');
    }

    // No to-do disappeared (deleted ones are tombstones, still there).
    final ids = {
      for (final t
          in await devices.first.db.select(devices.first.db.todos).get())
        t.id,
    };
    expect(ids, containsAll(todoIds), reason: 'seed $seed lost a to-do');

    // No journal text that nobody built on was lost: every "leaf" save
    // is the entry or a conflict copy.
    final parents = {for (final s in saves) s.parent};
    final rows = await devices.first.db
        .select(devices.first.db.journalEntries)
        .get();
    for (final s in saves) {
      if (parents.contains(s.stamp) || s.body.trim().isEmpty) continue;
      final kept = rows.any(
        (r) =>
            r.date == s.date && r.deletedAt == null && r.bodyMarkdown == s.body,
      );
      expect(kept, isTrue, reason: 'seed $seed lost journal text "${s.body}"');
    }
  } finally {
    for (final d in devices) {
      await d.close();
    }
  }
}
