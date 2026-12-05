import 'dart:async';

import 'package:drift/drift.dart';
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

import '../../core/dates.dart';
import '../../core/hlc.dart';
import '../../sync/paths.dart';
import '../db/database.dart';
import '../models/habit_week.dart';

/// Habits and habit checks: the only code that writes the `habits` and
/// `habit_checks` tables.
///
/// - Library edits stamp the habit and queue `settings.json` (the library
///   lives there in Drive). Archiving hides a habit from Today and the grid;
///   deleting tombstones it.
/// - A check is one row per habit per day with a `count`. Its id is derived
///   from the habit and the date (UUID v5), so two devices checking the same
///   habit on the same day write the same row and sync merges them as one
///   item instead of doubling up. Unchecking sets the count to 0.
/// - Until weekly setup (M1.5) picks habits per week, a week's habits are
///   all active habits in the library, in the order they were created.
class HabitRepository {
  HabitRepository(this._db, this._hlc, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final Hlc _hlc;
  final DateTime Function() _now;
  static const _uuid = Uuid();

  /// Namespace for habit-check ids (a fixed random UUID).
  static const _checkNamespace = '6f2c9a4e-1b7d-4c58-9e3a-52d0b8f1c7a6';

  /// The id of [habitId]'s check row on [date].
  static String checkId(String habitId, String date) =>
      _uuid.v5(_checkNamespace, '$habitId/$date');

  // ---------- library ----------

  /// Every habit that isn't deleted, active ones first, each group in the
  /// order created.
  Stream<List<Habit>> watchLibrary() =>
      (_db.select(_db.habits)
            ..where((h) => h.deletedAt.isNull())
            ..orderBy([
              (h) => OrderingTerm(expression: h.archived),
              (h) => OrderingTerm(expression: h.id),
            ]))
          .watch();

  Future<Habit?> byId(String id) =>
      (_db.select(_db.habits)..where((h) => h.id.equals(id))).getSingleOrNull();

  /// Adds a habit. Returns null (and writes nothing) if the name is blank or
  /// no day is chosen. [targetCount] is clamped to 1–[maxHabitTarget].
  Future<Habit?> add(
    String name, {
    int daysOfWeek = everyDay,
    int targetCount = 1,
  }) async {
    final n = name.trim();
    final days = daysOfWeek & everyDay;
    if (n.isEmpty || days == 0) return null;
    return _db.transaction(() async {
      final id = _uuid.v7(
        config: V7Options(_now().millisecondsSinceEpoch, null),
      );
      await _db
          .into(_db.habits)
          .insert(
            HabitsCompanion.insert(
              id: id,
              updatedAt: _hlc.next(),
              deviceId: _hlc.deviceId,
              name: n,
              daysOfWeek: Value(days),
              targetCount: Value(targetCount.clamp(1, maxHabitTarget)),
            ),
          );
      await _enqueue([settingsFilePath]);
      return (await byId(id))!;
    });
  }

  /// Changes any of name, days and target. Invalid values (blank name, no
  /// days) leave that field as it was.
  Future<void> edit(
    String id, {
    String? name,
    int? daysOfWeek,
    int? targetCount,
  }) {
    final n = name?.trim();
    final days = daysOfWeek == null ? null : daysOfWeek & everyDay;
    return _updateHabit(
      id,
      HabitsCompanion(
        name: n == null || n.isEmpty ? const Value.absent() : Value(n),
        daysOfWeek: days == null || days == 0
            ? const Value.absent()
            : Value(days),
        targetCount: targetCount == null
            ? const Value.absent()
            : Value(targetCount.clamp(1, maxHabitTarget)),
      ),
    );
  }

  Future<void> archive(String id) =>
      _updateHabit(id, const HabitsCompanion(archived: Value(true)));

  Future<void> unarchive(String id) =>
      _updateHabit(id, const HabitsCompanion(archived: Value(false)));

  /// Tombstones the habit; [restore] brings it back. Its checks stay.
  Future<void> delete(String id) =>
      _updateHabit(id, HabitsCompanion(deletedAt: Value(_now())));

  Future<void> restore(String id) =>
      _updateHabit(id, const HabitsCompanion(deletedAt: Value(null)));

  // ---------- the week ----------

  /// The habits shown for a week, in order.
  SimpleSelectStatement<$HabitsTable, Habit> _weekHabitsQuery() =>
      _db.select(_db.habits)
        ..where((h) => h.deletedAt.isNull() & h.archived.equals(false))
        ..orderBy([(h) => OrderingTerm(expression: h.id)]);

  SimpleSelectStatement<$HabitChecksTable, HabitCheck> _checksQuery(
    String from,
    String to,
  ) =>
      _db.select(_db.habitChecks)
        ..where((c) => c.date.isBetweenValues(from, to) & c.deletedAt.isNull());

  /// The habit grid for the ISO week containing [date], kept up to date.
  Stream<HabitWeek> watchWeek(String date) {
    final day = DateTime.parse(date);
    final days = isoWeekDays(day);
    return _combine(
      _weekHabitsQuery().watch(),
      _checksQuery(dateKey(days.first), dateKey(days.last)).watch(),
      (habits, checks) =>
          buildHabitWeek(day: day, habits: habits, checks: checks),
    );
  }

  Future<HabitWeek> loadWeek(String date) async {
    final day = DateTime.parse(date);
    final days = isoWeekDays(day);
    return buildHabitWeek(
      day: day,
      habits: await _weekHabitsQuery().get(),
      checks: await _checksQuery(dateKey(days.first), dateKey(days.last)).get(),
    );
  }

  // ---------- checks ----------

  Future<int> countOn(String habitId, String date) async {
    final row = await (_db.select(
      _db.habitChecks,
    )..where((c) => c.id.equals(checkId(habitId, date)))).getSingleOrNull();
    return row == null || row.deletedAt != null ? 0 : row.count;
  }

  /// The one-tap check: one more, or back to none once the target is
  /// reached (so a once-a-day habit toggles).
  ///
  /// Returns true if this tap completed the week's grid.
  Future<bool> tap(String habitId, String date) => _db.transaction(() async {
    final habit = await byId(habitId);
    if (habit == null) return false;
    final count = await countOn(habitId, date);
    return _setCount(habit, date, count >= habit.targetCount ? 0 : count + 1);
  });

  /// One check fewer (long-press or right-click on a multi-count habit).
  Future<bool> undoOne(String habitId, String date) =>
      _db.transaction(() async {
        final habit = await byId(habitId);
        if (habit == null) return false;
        final count = await countOn(habitId, date);
        if (count == 0) return false;
        return _setCount(habit, date, count - 1);
      });

  /// Sets the count directly, clamped to 0–target.
  Future<bool> setCount(String habitId, String date, int count) =>
      _db.transaction(() async {
        final habit = await byId(habitId);
        if (habit == null) return false;
        return _setCount(habit, date, count);
      });

  /// Writes the check row. Days after today can't be checked. Returns true
  /// if the week's grid went from incomplete to complete.
  Future<bool> _setCount(Habit habit, String date, int count) async {
    if (date.compareTo(dateKey(_now())) > 0) return false;
    final value = count.clamp(0, habit.targetCount);
    if (value == await countOn(habit.id, date)) return false;
    final before = await loadWeek(date);
    await _db
        .into(_db.habitChecks)
        .insertOnConflictUpdate(
          HabitChecksCompanion.insert(
            id: checkId(habit.id, date),
            updatedAt: _hlc.next(),
            deviceId: _hlc.deviceId,
            date: date,
            habitId: habit.id,
            count: Value(value),
            deletedAt: const Value(null),
          ),
        );
    await _enqueue([dayFilePath(date)]);
    final after = await loadWeek(date);
    return !before.complete && after.complete;
  }

  // ---------- internals ----------

  Future<void> _updateHabit(String id, HabitsCompanion change) =>
      _db.transaction(() async {
        if (await byId(id) == null) return;
        await (_db.update(_db.habits)..where((h) => h.id.equals(id))).write(
          change.copyWith(
            updatedAt: Value(_hlc.next()),
            deviceId: Value(_hlc.deviceId),
          ),
        );
        await _enqueue([settingsFilePath]);
      });

  Future<void> _enqueue(Iterable<String> paths) async {
    final at = _now();
    for (final p in paths.toSet()) {
      await _db
          .into(_db.outbox)
          .insert(
            OutboxCompanion.insert(filePath: p, enqueuedAt: at),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }
}

/// Emits [combine] of the latest values of [a] and [b] once both have
/// emitted, and again whenever either does.
Stream<R> _combine<A, B, R>(
  Stream<A> a,
  Stream<B> b,
  R Function(A, B) combine,
) {
  late StreamController<R> out;
  StreamSubscription<A>? subA;
  StreamSubscription<B>? subB;
  A? lastA;
  B? lastB;
  var hasA = false, hasB = false;
  void emit() {
    if (hasA && hasB) out.add(combine(lastA as A, lastB as B));
  }

  out = StreamController<R>(
    onListen: () {
      subA = a.listen((v) {
        lastA = v;
        hasA = true;
        emit();
      }, onError: out.addError);
      subB = b.listen((v) {
        lastB = v;
        hasB = true;
        emit();
      }, onError: out.addError);
    },
    onPause: () {
      subA?.pause();
      subB?.pause();
    },
    onResume: () {
      subA?.resume();
      subB?.resume();
    },
    onCancel: () async {
      await subA?.cancel();
      await subB?.cancel();
    },
  );
  return out.stream;
}
