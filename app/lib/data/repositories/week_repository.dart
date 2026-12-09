import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/dates.dart';
import '../../core/hlc.dart';
import '../../core/streams.dart';
import '../../sync/paths.dart';
import '../db/database.dart';
import '../models/week_plan.dart';

/// Weeks and their chosen habits: the only code that writes the `weeks`
/// and `week_habits` tables.
///
/// - One `weeks` row per ISO week, with an id derived from the week (UUID
///   v5), so two devices planning the same week write the same item.
/// - One `week_habits` row per habit chosen for a week, also with a derived
///   id; a habit taken out of the week is tombstoned, and choosing it again
///   revives the same row.
/// - Saving a setup writes only what changed, stamps it, and queues the
///   week's file (`YYYY/weeks/<week>.json`).
class WeekRepository {
  WeekRepository(this._db, this._hlc, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final Hlc _hlc;
  final DateTime Function() _now;
  static const _uuid = Uuid();

  /// Namespace for week and week-habit ids (a fixed random UUID).
  static const _namespace = '0b8f3d52-6a1e-4c97-8d24-e57a9c13f6b0';

  static String weekId(String isoWeek) => _uuid.v5(_namespace, 'week/$isoWeek');

  static String weekHabitId(String isoWeek, String habitId) =>
      _uuid.v5(_namespace, 'week-habit/$isoWeek/$habitId');

  Stream<Week?> watchWeek(String isoWeek) => _week(isoWeek).watchSingleOrNull();

  Future<Week?> week(String isoWeek) => _week(isoWeek).getSingleOrNull();

  /// The week's top 3, kept up to date; empty before any are set.
  Stream<List<Priority>> watchPriorities(String isoWeek) =>
      watchWeek(isoWeek).map((w) => decodePriorities(w?.top3));

  /// Whether the weekly setup for [isoWeek] was ever finished.
  Stream<bool> watchSetUp(String isoWeek) =>
      watchWeek(isoWeek).map((w) => w?.setupDoneAt != null);

  /// The setup that decides [isoWeek]'s habits (see [weekHabitList]).
  Stream<WeekSelection?> watchSelection(String isoWeek) =>
      watchWeekSelection(_db, isoWeek);

  Future<WeekSelection?> selection(String isoWeek) =>
      loadWeekSelection(_db, isoWeek);

  /// Finishes the weekly setup of [isoWeek]: its habits are [habitIds] in
  /// that order (duplicates ignored) and its top 3 are [priorities] (blanks
  /// left out). Habits already chosen but not in [habitIds] are taken out.
  Future<void> saveSetup(
    String isoWeek, {
    required List<String> habitIds,
    required List<Priority> priorities,
  }) {
    mondayOfIsoWeek(isoWeek); // throws on a bad week id
    return _db.transaction(() async {
      final top3 = encodePriorities(priorities);
      final row = await week(isoWeek);
      final setupAt = _now();
      if (row == null) {
        await _db
            .into(_db.weeks)
            .insert(
              WeeksCompanion.insert(
                id: weekId(isoWeek),
                updatedAt: _hlc.next(),
                deviceId: _hlc.deviceId,
                isoWeek: isoWeek,
                top3: Value(top3),
                setupDoneAt: Value(setupAt),
              ),
            );
      } else {
        await (_db.update(_db.weeks)..where((w) => w.id.equals(row.id))).write(
          WeeksCompanion(
            updatedAt: Value(_hlc.next()),
            deviceId: Value(_hlc.deviceId),
            top3: Value(top3),
            setupDoneAt: Value(setupAt),
            deletedAt: const Value(null),
          ),
        );
      }

      final existing = {
        for (final r in await (_db.select(
          _db.weekHabits,
        )..where((r) => r.isoWeek.equals(isoWeek))).get())
          r.habitId: r,
      };
      final ids = habitIds.toSet().toList();
      for (var i = 0; i < ids.length; i++) {
        final old = existing.remove(ids[i]);
        if (old != null && old.deletedAt == null && old.sortOrder == i) {
          continue;
        }
        await _db
            .into(_db.weekHabits)
            .insertOnConflictUpdate(
              WeekHabitsCompanion.insert(
                id: weekHabitId(isoWeek, ids[i]),
                updatedAt: _hlc.next(),
                deviceId: _hlc.deviceId,
                isoWeek: isoWeek,
                habitId: ids[i],
                sortOrder: Value(i),
                deletedAt: const Value(null),
              ),
            );
      }
      for (final old in existing.values) {
        if (old.deletedAt != null) continue;
        await (_db.update(
          _db.weekHabits,
        )..where((r) => r.id.equals(old.id))).write(
          WeekHabitsCompanion(
            updatedAt: Value(_hlc.next()),
            deviceId: Value(_hlc.deviceId),
            deletedAt: Value(setupAt),
          ),
        );
      }

      await _db
          .into(_db.outbox)
          .insert(
            OutboxCompanion.insert(
              filePath: weekFilePath(isoWeek),
              enqueuedAt: setupAt,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    });
  }

  SimpleSelectStatement<$WeeksTable, Week> _week(String isoWeek) =>
      _db.select(_db.weeks)
        ..where((w) => w.isoWeek.equals(isoWeek) & w.deletedAt.isNull());
}

// ---------- the setup that applies to a week ----------
//
// Top-level so HabitRepository can read a week's habits without owning
// the weeks tables.

/// The latest finished setup at or before [isoWeek] (ISO week ids sort
/// correctly as text).
SimpleSelectStatement<$WeeksTable, Week> _lastSetupQuery(
  AppDatabase db,
  String isoWeek,
) => db.select(db.weeks)
  ..where(
    (w) =>
        w.isoWeek.isSmallerOrEqualValue(isoWeek) &
        w.setupDoneAt.isNotNull() &
        w.deletedAt.isNull(),
  )
  ..orderBy([
    (w) => OrderingTerm(expression: w.isoWeek, mode: OrderingMode.desc),
  ])
  ..limit(1);

SimpleSelectStatement<$WeekHabitsTable, WeekHabit> _chosenQuery(
  AppDatabase db,
  String isoWeek,
) => db.select(db.weekHabits)
  ..where((r) => r.isoWeek.equals(isoWeek) & r.deletedAt.isNull())
  ..orderBy([
    (r) => OrderingTerm(expression: r.sortOrder),
    (r) => OrderingTerm(expression: r.habitId),
  ]);

WeekSelection _selection(Week w, List<WeekHabit> rows) => WeekSelection(
  isoWeek: w.isoWeek,
  setupAt: w.setupDoneAt!,
  habitIds: [for (final r in rows) r.habitId],
);

Future<WeekSelection?> loadWeekSelection(AppDatabase db, String isoWeek) async {
  final w = await _lastSetupQuery(db, isoWeek).getSingleOrNull();
  if (w == null) return null;
  return _selection(w, await _chosenQuery(db, w.isoWeek).get());
}

Stream<WeekSelection?> watchWeekSelection(AppDatabase db, String isoWeek) =>
    combineLatest2(
      _lastSetupQuery(db, isoWeek).watchSingleOrNull(),
      // Every chosen habit up to this week: few rows (about five a week),
      // and one stream that doesn't depend on which week turns out last.
      (db.select(db.weekHabits)..where(
            (r) =>
                r.isoWeek.isSmallerOrEqualValue(isoWeek) & r.deletedAt.isNull(),
          ))
          .watch(),
      (Week? w, List<WeekHabit> rows) {
        if (w == null) return null;
        final mine = rows.where((r) => r.isoWeek == w.isoWeek).toList()
          ..sort((a, b) {
            final c = a.sortOrder.compareTo(b.sortOrder);
            return c != 0 ? c : a.habitId.compareTo(b.habitId);
          });
        return _selection(w, mine);
      },
    );
