import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/hlc.dart';
import '../../sync/paths.dart';
import '../db/database.dart';
import '../db/outbox.dart';
import '../models/field_stamps.dart';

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
/// - Each field carries its own edit stamp, so sync merges mood and
///   gratitude separately.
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
    return _set(
      date,
      'mood',
      (d) => d?.mood == mood,
      DaysCompanion(mood: Value(mood)),
    );
  }

  /// Sets [date]'s gratitude line. It is one line: line breaks become
  /// spaces, and the ends are trimmed. Blank clears it.
  Future<void> setGratitude(String date, String? text) {
    final line = text?.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' ').trim();
    final value = (line == null || line.isEmpty) ? null : line;
    return _set(
      date,
      'gratitude',
      (d) => d?.gratitude == value,
      DaysCompanion(gratitude: Value(value)),
    );
  }

  /// Writes one field and its own stamp (see `days.field_stamps`).
  Future<void> _set(
    String date,
    String field,
    bool Function(Day?) unchanged,
    DaysCompanion change,
  ) => _db.transaction(() async {
    final row = await day(date);
    if (unchanged(row)) return;
    final stamp = _hlc.next();
    final stamps = row == null ? <String, String>{} : dayFieldStamps(row);
    stamps[field] = stamp;
    final write = change.copyWith(
      updatedAt: Value(stamp),
      deviceId: Value(_hlc.deviceId),
      fieldStamps: Value(encodeFieldStamps(stamps)),
    );
    if (row == null) {
      await _db
          .into(_db.days)
          .insert(write.copyWith(id: Value(dayId(date)), date: Value(date)));
    } else {
      await (_db.update(
        _db.days,
      )..where((d) => d.id.equals(row.id))).write(write);
    }
    await enqueueFiles(_db, [dayFilePath(date)], _now());
  });

  SimpleSelectStatement<$DaysTable, Day> _day(String date) =>
      _db.select(_db.days)..where((d) => d.date.equals(date));
}
