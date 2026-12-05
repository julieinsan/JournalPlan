import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/hlc.dart';

void main() {
  test('format matches the documented shape', () {
    final hlc = Hlc('mac-1a2b', now: () => DateTime.utc(2026, 12, 3, 10));
    expect(hlc.next(), '2026-12-03T10:00:00.000Z-0000-mac-1a2b');
  });

  test('same millisecond: counter advances; new millisecond resets it', () {
    var now = DateTime.utc(2026, 12, 3, 10);
    final hlc = Hlc('d', now: () => now);
    final a = hlc.next();
    final b = hlc.next();
    expect(b, '2026-12-03T10:00:00.000Z-0001-d');
    now = now.add(const Duration(milliseconds: 1));
    final c = hlc.next();
    expect(c, '2026-12-03T10:00:00.001Z-0000-d');
    expect([c, a, b]..sort(), [a, b, c]);
  });

  test('never goes backwards when the wall clock does', () {
    var now = DateTime.utc(2026, 12, 3, 10);
    final hlc = Hlc('d', now: () => now);
    final first = hlc.next();
    now = now.subtract(const Duration(minutes: 5));
    final second = hlc.next();
    expect(second.compareTo(first), greaterThan(0));
  });

  test('observe moves past a stamp from a fast clock', () {
    final hlc = Hlc('mac', now: () => DateTime.utc(2026, 12, 3, 10));
    const phone = '2026-12-03T10:00:40.000Z-0003-android-9';
    hlc.observe(phone);
    expect(hlc.next().compareTo(phone), greaterThan(0));
    // Older and garbage stamps change nothing.
    hlc
      ..observe('2020-01-01T00:00:00.000Z-0000-x')
      ..observe('not a stamp')
      ..observe(null);
    expect(hlc.next().compareTo(phone), greaterThan(0));
  });

  test('local time is stored as UTC', () {
    final local = DateTime(2026, 12, 3, 10);
    final hlc = Hlc('d', now: () => local);
    final p = Hlc.parse(hlc.next())!;
    expect(p.ms, local.millisecondsSinceEpoch);
    expect(p.deviceId, 'd');
  });

  test('counter overflow borrows the next millisecond', () {
    final hlc = Hlc('d', now: () => DateTime.utc(2026, 12, 3, 10))
      ..observe('2026-12-03T10:00:00.000Z-ffff-d');
    expect(hlc.next(), '2026-12-03T10:00:00.001Z-0000-d');
  });

  test('device id with dashes parses', () {
    final p = Hlc.parse('2026-12-03T10:00:00.000Z-00a1-mac-3f9a1c2e')!;
    expect(p.counter, 0xa1);
    expect(p.deviceId, 'mac-3f9a1c2e');
  });
}
