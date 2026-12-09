import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/dates.dart';
import '../../core/hlc.dart';
import '../../sync/paths.dart';
import '../db/database.dart';

/// To-dos: the only code that writes the `todos` table.
///
/// Every write stamps `updatedAt` (HLC) and `deviceId`, and puts the
/// affected day file(s) in the outbox for the sync engine (M1.6).
/// Deletes are tombstones (`deletedAt`), so they can sync and be undone.
///
/// Dates are day keys (`2026-12-03`), which sort correctly as text, so
/// "earlier day" is a plain string comparison across months and years.
class TodoRepository {
  TodoRepository(this._db, this._hlc, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final Hlc _hlc;
  final DateTime Function() _now;
  static const _uuid = Uuid();

  String get _todayKey => dateKey(_now());

  /// The live to-dos of [date], in list order.
  Stream<List<Todo>> watchDay(String date) => _dayQuery(date).watch();

  SimpleSelectStatement<$TodosTable, Todo> _dayQuery(String date) =>
      _db.select(_db.todos)
        ..where((t) => t.date.equals(date) & t.deletedAt.isNull())
        ..orderBy([
          (t) => OrderingTerm(expression: t.sortOrder),
          (t) => OrderingTerm(expression: t.id),
        ]);

  /// Unfinished to-dos per day from [from] to [to] inclusive; days with
  /// none are left out.
  Stream<Map<String, int>> watchOpenCounts(String from, String to) {
    final count = _db.todos.id.count();
    final q = _db.selectOnly(_db.todos)
      ..addColumns([_db.todos.date, count])
      ..where(
        _db.todos.date.isBetweenValues(from, to) &
            _db.todos.done.equals(false) &
            _db.todos.deletedAt.isNull(),
      )
      ..groupBy([_db.todos.date]);
    return q.watch().map(
      (rows) => {for (final r in rows) r.read(_db.todos.date)!: r.read(count)!},
    );
  }

  /// Unfinished to-dos dated [today] or earlier that were first planned
  /// for [originThrough] or earlier (the day they were carried from, else
  /// their own day): what a week left open. Oldest first.
  Stream<List<Todo>> watchStillOpen({
    required String today,
    required String originThrough,
  }) {
    final origin = coalesce([_db.todos.carriedFrom, _db.todos.date]);
    return (_db.select(_db.todos)
          ..where(
            (t) =>
                t.date.isSmallerOrEqualValue(today) &
                origin.isSmallerOrEqualValue(originThrough) &
                t.done.equals(false) &
                t.deletedAt.isNull(),
          )
          ..orderBy([
            (_) => OrderingTerm(expression: origin),
            (t) => OrderingTerm(expression: t.date),
            (t) => OrderingTerm(expression: t.sortOrder),
            (t) => OrderingTerm(expression: t.id),
          ]))
        .watch();
  }

  Future<Todo?> byId(String id) =>
      (_db.select(_db.todos)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Adds [text] at the end of [date]'s list. Blank text is ignored.
  Future<Todo?> add(String date, String text, {String? dueDate}) async {
    final body = text.trim();
    if (body.isEmpty) return null;
    return _db.transaction(() async {
      final id = _uuid.v7();
      await _db
          .into(_db.todos)
          .insert(
            TodosCompanion.insert(
              id: id,
              updatedAt: _hlc.next(),
              deviceId: _hlc.deviceId,
              date: date,
              body: body,
              dueDate: Value(dueDate),
              sortOrder: Value(await _edgeSortOrder(date, last: true) + 1),
            ),
          );
      await _enqueue([date]);
      return (await byId(id))!;
    });
  }

  /// Checks or unchecks a to-do. Unchecking one on an earlier day moves it
  /// to today as carried, the same as carry-over would at the next launch.
  Future<void> setDone(String id, {required bool done}) =>
      _db.transaction(() async {
        final row = await byId(id);
        if (row == null || row.done == done) return;
        final today = _todayKey;
        if (!done && row.date.compareTo(today) < 0) {
          await _moveToToday([row], today);
          await _stamp(id, const TodosCompanion(done: Value(false)));
          return;
        }
        await _stamp(id, TodosCompanion(done: Value(done)));
        await _enqueue([row.date]);
      });

  Future<void> editText(String id, String text) async {
    final body = text.trim();
    if (body.isEmpty) return;
    await _update(id, TodosCompanion(body: Value(body)));
  }

  /// Sets or (with null) clears the due date.
  Future<void> setDueDate(String id, String? dueDate) =>
      _update(id, TodosCompanion(dueDate: Value(dueDate)));

  /// Puts [date]'s to-dos in the order of [orderedIds]. Only rows whose
  /// position changed are rewritten.
  Future<void> reorder(String date, List<String> orderedIds) =>
      _db.transaction(() async {
        final rows = {for (final t in await _dayQuery(date).get()) t.id: t};
        var changed = false;
        for (var i = 0; i < orderedIds.length; i++) {
          final row = rows[orderedIds[i]];
          if (row == null || row.sortOrder == i) continue;
          await _stamp(row.id, TodosCompanion(sortOrder: Value(i)));
          changed = true;
        }
        if (changed) await _enqueue([date]);
      });

  /// Moves the to-do at [from] to [to] (indexes in [date]'s list).
  Future<void> move(String date, int from, int to) async {
    final ids = [for (final t in await _dayQuery(date).get()) t.id];
    if (from < 0 || from >= ids.length) return;
    final target = to.clamp(0, ids.length - 1);
    if (target == from) return;
    ids.insert(target, ids.removeAt(from));
    await reorder(date, ids);
  }

  /// Tombstones the to-do; [restore] brings it back.
  Future<void> delete(String id) =>
      _update(id, TodosCompanion(deletedAt: Value(_now())));

  Future<void> restore(String id) =>
      _update(id, const TodosCompanion(deletedAt: Value(null)));

  /// Moves every unfinished to-do from days before today onto today, at the
  /// top in their original order, marked with the day they were first
  /// planned for. Safe to run any number of times. Returns how many moved.
  Future<int> carryOver() => _db.transaction(() async {
    final today = _todayKey;
    final stale =
        await (_db.select(_db.todos)
              ..where(
                (t) =>
                    t.date.isSmallerThanValue(today) &
                    t.done.equals(false) &
                    t.deletedAt.isNull(),
              )
              ..orderBy([
                (t) => OrderingTerm(expression: t.date),
                (t) => OrderingTerm(expression: t.sortOrder),
                (t) => OrderingTerm(expression: t.id),
              ]))
            .get();
    if (stale.isNotEmpty) await _moveToToday(stale, today);
    return stale.length;
  });

  // ---------- internals ----------

  /// Puts [rows] at the top of [today]'s list (in the given order) without
  /// touching the rows already there.
  Future<void> _moveToToday(List<Todo> rows, String today) async {
    final top = await _edgeSortOrder(today, last: false);
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      await _stamp(
        r.id,
        TodosCompanion(
          date: Value(today),
          carriedFrom: Value(r.carriedFrom ?? r.date),
          sortOrder: Value(top - rows.length + i),
        ),
      );
    }
    await _enqueue({today, for (final r in rows) r.date});
  }

  /// Highest (or lowest) sortOrder on [date]; 0 for an empty day when
  /// asking for the lowest, -1 when asking for the highest.
  Future<int> _edgeSortOrder(String date, {required bool last}) async {
    final col = _db.todos.sortOrder;
    final agg = last ? col.max() : col.min();
    final q = _db.selectOnly(_db.todos)
      ..addColumns([agg])
      ..where(_db.todos.date.equals(date) & _db.todos.deletedAt.isNull());
    return (await q.getSingle()).read(agg) ?? (last ? -1 : 0);
  }

  Future<void> _update(String id, TodosCompanion change) =>
      _db.transaction(() async {
        final row = await byId(id);
        if (row == null) return;
        await _stamp(id, change);
        await _enqueue([row.date]);
      });

  Future<void> _stamp(String id, TodosCompanion change) =>
      (_db.update(_db.todos)..where((t) => t.id.equals(id))).write(
        change.copyWith(
          updatedAt: Value(_hlc.next()),
          deviceId: Value(_hlc.deviceId),
        ),
      );

  Future<void> _enqueue(Iterable<String> dates) async {
    final at = _now();
    for (final d in dates.toSet()) {
      await _db
          .into(_db.outbox)
          .insert(
            OutboxCompanion.insert(filePath: dayFilePath(d), enqueuedAt: at),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }
}
