/// Hybrid logical clock (BUILD-PLAN §2.3).
///
/// Every synced edit is stamped with a string like
/// `2026-12-03T10:00:00.000Z-0000-mac-1a2b`:
///
/// - wall time in UTC, ISO-8601 with milliseconds (fixed width),
/// - a 4-digit hex counter that orders edits within the same millisecond,
/// - the device id, which breaks exact ties.
///
/// Because every part is fixed width (or last), plain string comparison
/// orders stamps correctly. The clock never goes backwards: if the wall
/// clock is behind the last stamp seen (ours or another device's), the
/// counter advances instead, so a phone whose clock is 40 s fast can't
/// make this device's later edits lose.
library;

class Hlc {
  Hlc(this.deviceId, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final String deviceId;
  final DateTime Function() _now;

  int _lastMs = 0;
  int _counter = 0;

  static const _maxCounter = 0xFFFF;

  /// A new stamp, greater than every stamp issued or observed so far.
  String next() {
    final wall = _now().toUtc().millisecondsSinceEpoch;
    if (wall > _lastMs) {
      _lastMs = wall;
      _counter = 0;
    } else if (_counter < _maxCounter) {
      _counter++;
    } else {
      // 65,536 edits in one millisecond: borrow the next millisecond.
      _lastMs++;
      _counter = 0;
    }
    return format(_lastMs, _counter, deviceId);
  }

  /// Moves the clock past [stamp] (from the local DB at startup, or from
  /// another device during sync). Unparseable stamps are ignored.
  void observe(String? stamp) {
    final p = stamp == null ? null : parse(stamp);
    if (p == null) return;
    if (p.ms > _lastMs || (p.ms == _lastMs && p.counter > _counter)) {
      _lastMs = p.ms;
      _counter = p.counter;
    }
  }

  static String format(int ms, int counter, String deviceId) {
    final time = DateTime.fromMillisecondsSinceEpoch(
      ms,
      isUtc: true,
    ).toIso8601String();
    return '$time-${counter.toRadixString(16).padLeft(4, '0')}-$deviceId';
  }

  /// Splits a stamp into its parts, or null if it isn't one.
  static ({int ms, int counter, String deviceId})? parse(String stamp) {
    // 2026-12-03T10:00:00.000Z = 24 chars, then -CCCC- (6), then device.
    if (stamp.length < 31 || stamp[24] != '-' || stamp[29] != '-') return null;
    final time = DateTime.tryParse(stamp.substring(0, 24));
    final counter = int.tryParse(stamp.substring(25, 29), radix: 16);
    if (time == null || counter == null) return null;
    return (
      ms: time.millisecondsSinceEpoch,
      counter: counter,
      deviceId: stamp.substring(30),
    );
  }
}
