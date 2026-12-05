import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/autosave.dart';

void main() {
  late List<String> saved;
  Autosave make({String initial = '', Future<void> Function(String)? save}) =>
      Autosave(
        initial: initial,
        save:
            save ??
            (v) async {
              saved.add(v);
            },
      );

  setUp(() => saved = []);

  test('saves once, 800 ms after the last edit', () {
    fakeAsync((t) {
      final a = make();
      a.changed('H');
      t.elapse(const Duration(milliseconds: 500));
      a.changed('He');
      t.elapse(const Duration(milliseconds: 500));
      a.changed('Hey');
      t.elapse(const Duration(milliseconds: 799));
      expect(saved, isEmpty);
      expect(a.status.value, AutosaveStatus.pending);
      t.elapse(const Duration(milliseconds: 1));
      t.flushMicrotasks();
      expect(saved, ['Hey']);
      expect(a.status.value, AutosaveStatus.saved);
      expect(a.dirty, isFalse);
    });
  });

  test('continuous typing still saves at least every 5 s', () {
    fakeAsync((t) {
      final a = make();
      // One keystroke every 300 ms for 12 s: the debounce never fires.
      for (var i = 1; i <= 40; i++) {
        a.changed('x' * i);
        t.elapse(const Duration(milliseconds: 300));
      }
      // Saved at ~5 s and ~10 s while typing.
      expect(saved, hasLength(2));
      expect(saved.first.length, inInclusiveRange(16, 17));
      t.elapse(const Duration(seconds: 1));
      expect(saved.last, 'x' * 40);
      expect(saved, hasLength(3));
    });
  });

  test('flush saves at once and completes when stored', () {
    fakeAsync((t) {
      final a = make();
      a.changed('Dear diary');
      var done = false;
      a.flush().then((_) => done = true);
      t.flushMicrotasks();
      expect(saved, ['Dear diary']);
      expect(done, isTrue);
      // The timers were cancelled: no second save later.
      t.elapse(const Duration(seconds: 10));
      expect(saved, hasLength(1));
    });
  });

  test('flush with nothing typed saves nothing', () {
    fakeAsync((t) {
      final a = make(initial: 'Loaded');
      a.flush();
      t.flushMicrotasks();
      expect(saved, isEmpty);
      expect(a.status.value, AutosaveStatus.idle);
    });
  });

  test('typing and undoing back to the stored text saves nothing', () {
    fakeAsync((t) {
      final a = make(initial: 'Loaded');
      a.changed('Loaded!');
      a.changed('Loaded');
      t.elapse(const Duration(seconds: 10));
      expect(saved, isEmpty);
      expect(a.status.value, AutosaveStatus.idle);
      expect(a.dirty, isFalse);
    });
  });

  test('saves run in order, one at a time, ending with the latest text', () {
    fakeAsync((t) {
      final gates = <Completer<void>>[];
      var running = 0;
      var maxRunning = 0;
      final a = make(
        save: (v) async {
          running++;
          maxRunning = running > maxRunning ? running : maxRunning;
          final g = Completer<void>();
          gates.add(g);
          await g.future;
          saved.add(v);
          running--;
        },
      );
      a.changed('one');
      a.flush();
      a.changed('two');
      a.flush();
      a.changed('three');
      t.elapse(const Duration(seconds: 1));
      // Release saves one by one.
      while (gates.any((g) => !g.isCompleted)) {
        gates.firstWhere((g) => !g.isCompleted).complete();
        t.flushMicrotasks();
      }
      expect(saved, ['one', 'two', 'three']);
      expect(maxRunning, 1);
      expect(a.status.value, AutosaveStatus.saved);
    });
  });

  test('a failed save keeps the text and retries on the next flush', () {
    fakeAsync((t) {
      var fail = true;
      final a = make(
        save: (v) async {
          if (fail) throw StateError('disk full');
          saved.add(v);
        },
      );
      final errors = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = old);

      a.changed('Important');
      t.elapse(const Duration(seconds: 1));
      expect(a.status.value, AutosaveStatus.failed);
      expect(a.dirty, isTrue);
      expect(errors, hasLength(1));

      fail = false;
      a.flush();
      t.flushMicrotasks();
      expect(saved, ['Important']);
      expect(a.status.value, AutosaveStatus.saved);
    });
  });

  test('dispose stops pending timers but a flush before it still lands', () {
    fakeAsync((t) {
      final a = make();
      a.changed('Last words');
      a.flush();
      a.dispose();
      t.elapse(const Duration(seconds: 10));
      expect(saved, ['Last words']);

      final b = make();
      b.changed('Dropped');
      b.dispose();
      t.elapse(const Duration(seconds: 10));
      expect(saved, ['Last words']);
    });
  });
}
