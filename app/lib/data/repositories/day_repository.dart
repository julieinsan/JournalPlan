import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/hlc.dart';
import '../../sync/paths.dart';
import '../db/database.dart';

/// Lowest and highest mood.
const int minMood = 1;
const int maxMood = 5;

/// The per-day fields of the `days` table: mood (1–5) and the gratitude
/// line. Prompts (Phase 3) will join them.
///
/// - One row per date, with an id derived from the date (UUID v5) so two
///   devices filling in the same day write the same item.
/// - No row is made just to store "nothing": clearing a value on a day
///   that has no row writes nothing.
/// - Every change stamps the row and queues the day's file
///   (`YYYY/days/<date>.json`), which also holds that day's to-dos and
///   habit checks.
class DayRepository {
  DayRepository(this._db, this._hlc, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final Hlc _hlc;
  final DateTime Function() _now;
  static const _uuid = Uuid();

  /// Namespace for day ids (a fixed random UUID).
  static const _namespace = 'ae895f6f-27fc-4d74-b2ce-f1a815066033';

  static String dayId(String date) => _uuid.v5(_namespace, 'day/$date');

  Stream<Day?> watchDay(String date) => _day(date).watchSingleOrNull();

  Future<Day?> day(String date) => _day(date).getSingleOrNull();

  /// Sets [date]'s mood, or clears it with null. Values outside 1–5 are
  /// refused with an [ArgumentError].
  Future<void> setMood(String date, int? mood) {
    if (mood != null && (mood < minMood || mood > maxMood)) {
      throw ArgumentError.value(mood, 'mood', 'must be $minMood–$maxMood');
    }
    return _set(date, (d) => d?.mood == mood, DaysCompanion(mood: Value(mood)));
  }

  /// Sets [date]'s gratitude line. It is one line: line breaks become
  /// spaces, and the ends are trimmed. Blank clears it.
  Future<void> setGratitude(String date, String? text) {
    final line = text?.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' ').trim();
    final value = (line == null || line.isEmpty) ? null : line;
    return _set(
      date,
      (d) => d?.gratitude == value,
      DaysCompanion(gratitude: Value(value)),
    );
  }

  Future<void> _set(
    String date,
    bool Function(Day?) unchanged,
    DaysCompanion change,
  ) => _db.transaction(() async {
    final row = await day(date);
    if (unchanged(row)) return;
    final stamp = change.copyWith(
      updatedAt: Value(_hlc.next()),
      deviceId: Value(_hlc.deviceId),
    );
    if (row == null) {
      await _db
          .into(_db.days)
          .insert(stamp.copyWith(id: Value(dayId(date)), date: Value(date)));
    } else {
      await (_db.update(
        _db.days,
      )..where((d) => d.id.equals(row.id))).write(stamp);
    }
    await _db
        .into(_db.outbox)
        .insert(
          OutboxCompanion.insert(
            filePath: dayFilePath(date),
            enqueuedAt: _now(),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  });

  SimpleSelectStatement<$DaysTable, Day> _day(String date) =>
      _db.select(_db.days)..where((d) => d.date.equals(date));
}
