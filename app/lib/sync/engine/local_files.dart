/// Database rows ⇄ sync files, one file at a time. The only sync code that
/// knows the tables; the merge rules work on the files' shape alone.
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/hlc.dart';
import '../../data/db/database.dart';
import '../../data/models/field_stamps.dart';
import '../../data/models/habit_week.dart' show maxHabitTarget;
import '../../data/repositories/day_repository.dart';
import '../../data/repositories/journal_repository.dart';
import '../../data/repositories/week_repository.dart';
import '../codec/journal_codec.dart';
import '../codec/sync_doc.dart';
import '../merge/merge.dart';
import '../paths.dart';

class LocalFiles {
  LocalFiles(this._db);

  final AppDatabase _db;

  // ---------- JSON files ----------

  /// The file [p] as this device's database has it, tombstones included.
  Future<SyncDoc> read(SyncPath p) => switch (p.kind) {
    SyncFileKind.settings => _readSettings(),
    SyncFileKind.day => _readDay(p.key),
    SyncFileKind.week => _readWeek(p.key),
    _ => throw ArgumentError('Not a JSON sync file: $p'),
  };

  /// Stores every item of [doc] that is newer than this device's copy.
  /// Items this build can't read (a hand edit gone wrong, a shape from a
  /// newer format) are left alone; they stay in the file.
  Future<void> write(SyncPath p, SyncDoc doc) => switch (p.kind) {
    SyncFileKind.settings => _writeSettings(doc),
    SyncFileKind.day => _writeDay(p.key, doc),
    SyncFileKind.week => _writeWeek(p.key, doc),
    _ => throw ArgumentError('Not a JSON sync file: $p'),
  };

  /// What to upload for [p]: this device's items merged over [base] (the
  /// copy last seen in Drive, which keeps keys from newer builds), without
  /// to-dos that have since moved to another day.
  Future<SyncDoc> forUpload(SyncPath p, SyncDoc? base) async {
    final local = await read(p);
    final merged = base == null ? local : mergeDocs(local, base);
    if (p.kind == SyncFileKind.day) {
      final todos = merged.collection('todos');
      final ids = [for (final t in todos) t['id'] as String];
      final rows = ids.isEmpty
          ? const <Todo>[]
          : await (_db.select(_db.todos)..where((t) => t.id.isIn(ids))).get();
      final elsewhere = {
        for (final r in rows)
          if (r.date != p.key) r.id,
      };
      if (elsewhere.isNotEmpty) {
        merged.items['todos'] = [
          for (final t in todos)
            if (!elsewhere.contains(t['id'])) t,
        ];
      }
    }
    return merged;
  }

  // ---------- journal ----------

  /// The journal row behind [p] (the day's entry or a conflict copy).
  Future<JournalEntry?> journalRow(SyncPath p) async {
    if (p.kind == SyncFileKind.journal) {
      return (_db.select(_db.journalEntries)
            ..where((e) => e.id.equals(JournalRepository.entryId(p.key))))
          .getSingleOrNull();
    }
    final copies = await (_db.select(
      _db.journalEntries,
    )..where((e) => e.date.equals(p.key) & e.conflictOf.isNotNull())).get();
    for (final c in copies) {
      if (journalPathOf(c) == p.path) return c;
    }
    return null;
  }

  /// Stores [f] over any local version. Nulls are written as nulls (a
  /// data class upsert would skip them and keep an old tombstone).
  Future<void> writeJournal(JournalFile f) => _db
      .into(_db.journalEntries)
      .insertOnConflictUpdate(f.toRow().toCompanion(false));

  // ---------- settings.json ----------

  static const _dayNames = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  Future<SyncDoc> _readSettings() async {
    final habits = await (_db.select(
      _db.habits,
    )..orderBy([(h) => OrderingTerm(expression: h.id)])).get();
    return SyncDoc(
      format: settingsFormat,
      items: {
        'habits': [
          for (final h in habits)
            {
              'id': h.id,
              'name': h.name,
              'days': [
                for (var i = 0; i < 7; i++)
                  if (h.daysOfWeek & (1 << i) != 0) _dayNames[i],
              ],
              'targetCount': h.targetCount,
              'goal': h.goalId,
              'archived': h.archived,
              ..._meta(h.updatedAt, h.deviceId, h.deletedAt),
            },
        ],
      },
    );
  }

  Future<void> _writeSettings(SyncDoc doc) async {
    final items = doc.collection('habits');
    final have = await _stamps(_db.habits, items);
    for (final i in items) {
      if (!_newer(i, have)) continue;
      final name = i['name'], days = i['days'];
      if (name is! String || days is! List) continue;
      var mask = 0;
      for (final d in days) {
        final at = _dayNames.indexOf('$d');
        if (at >= 0) mask |= 1 << at;
      }
      await _db
          .into(_db.habits)
          .insertOnConflictUpdate(
            HabitsCompanion.insert(
              id: i['id']! as String,
              updatedAt: i['updatedAt']! as String,
              deviceId: _device(i),
              deletedAt: Value(_date(i['deletedAt'])),
              name: name,
              daysOfWeek: Value(mask == 0 ? 0x7F : mask),
              targetCount: Value(
                _int(i['targetCount'], 1).clamp(1, maxHabitTarget),
              ),
              goalId: Value(i['goal'] is String ? i['goal']! as String : null),
              archived: Value(i['archived'] == true),
            ),
          );
    }
  }

  // ---------- days/<date>.json ----------

  Future<SyncDoc> _readDay(String date) async {
    final todos =
        await (_db.select(_db.todos)
              ..where((t) => t.date.equals(date))
              ..orderBy([
                (t) => OrderingTerm(expression: t.sortOrder),
                (t) => OrderingTerm(expression: t.id),
              ]))
            .get();
    final checks =
        await (_db.select(_db.habitChecks)
              ..where((c) => c.date.equals(date))
              ..orderBy([(c) => OrderingTerm(expression: c.habitId)]))
            .get();
    final day = await (_db.select(
      _db.days,
    )..where((d) => d.date.equals(date))).getSingleOrNull();

    final items = <String, Object?>{
      'todos': [
        for (final t in todos)
          {
            'id': t.id,
            'text': t.body,
            'done': t.done,
            'dueDate': t.dueDate,
            'carriedFrom': t.carriedFrom,
            'sortOrder': t.sortOrder,
            ..._meta(t.updatedAt, t.deviceId, t.deletedAt),
          },
      ],
      'habitChecks': [
        for (final c in checks)
          {
            'id': c.id,
            'habitId': c.habitId,
            'count': c.count,
            ..._meta(c.updatedAt, c.deviceId, c.deletedAt),
          },
      ],
    };
    if (day != null) {
      final stamps = dayFieldStamps(day);
      for (final f in dayFields) {
        final s = stamps[f];
        if (s == null) continue;
        items[f] = {
          'value': f == 'mood' ? day.mood : day.gratitude,
          'updatedAt': s,
          'deviceId': Hlc.parse(s)?.deviceId ?? day.deviceId,
        };
      }
    }
    return SyncDoc(format: dayFormat, header: {'date': date}, items: items);
  }

  Future<void> _writeDay(String date, SyncDoc doc) async {
    final todos = doc.collection('todos');
    final haveTodos = await _stamps(_db.todos, todos);
    for (final i in todos) {
      if (!_newer(i, haveTodos)) continue;
      final text = i['text'];
      if (text is! String) continue;
      await _db
          .into(_db.todos)
          .insertOnConflictUpdate(
            TodosCompanion.insert(
              id: i['id']! as String,
              updatedAt: i['updatedAt']! as String,
              deviceId: _device(i),
              deletedAt: Value(_date(i['deletedAt'])),
              date: date,
              body: text,
              done: Value(i['done'] == true),
              dueDate: Value(_str(i['dueDate'])),
              carriedFrom: Value(_str(i['carriedFrom'])),
              sortOrder: Value(_int(i['sortOrder'], 0)),
            ),
          );
    }

    final checks = doc.collection('habitChecks');
    final haveChecks = await _stamps(_db.habitChecks, checks);
    for (final i in checks) {
      if (!_newer(i, haveChecks)) continue;
      final habitId = i['habitId'];
      if (habitId is! String) continue;
      await _db
          .into(_db.habitChecks)
          .insertOnConflictUpdate(
            HabitChecksCompanion.insert(
              id: i['id']! as String,
              updatedAt: i['updatedAt']! as String,
              deviceId: _device(i),
              deletedAt: Value(_date(i['deletedAt'])),
              date: date,
              habitId: habitId,
              count: Value(_int(i['count'], 0).clamp(0, maxHabitTarget)),
            ),
          );
    }

    final row = await (_db.select(
      _db.days,
    )..where((d) => d.date.equals(date))).getSingleOrNull();
    final stamps = row == null ? <String, String>{} : dayFieldStamps(row);
    int? mood = row?.mood;
    String? gratitude = row?.gratitude;
    var changed = false;
    for (final f in dayFields) {
      final item = doc.single(f);
      if (item == null) continue;
      final s = item['updatedAt']! as String;
      final mine = stamps[f];
      if (mine != null && s.compareTo(mine) <= 0) continue;
      final v = item['value'];
      if (f == 'mood') {
        if (v != null && (v is! int || v < minMood || v > maxMood)) continue;
        mood = v as int?;
      } else {
        if (v != null && v is! String) continue;
        gratitude = v as String?;
      }
      stamps[f] = s;
      changed = true;
    }
    if (!changed) return;
    var latest = row?.updatedAt ?? '';
    for (final s in stamps.values) {
      if (s.compareTo(latest) > 0) latest = s;
    }
    await _db
        .into(_db.days)
        .insertOnConflictUpdate(
          DaysCompanion.insert(
            id: row?.id ?? DayRepository.dayId(date),
            updatedAt: latest,
            deviceId: Hlc.parse(latest)?.deviceId ?? row?.deviceId ?? '?',
            date: date,
            mood: Value(mood),
            gratitude: Value(gratitude),
            fieldStamps: Value(encodeFieldStamps(stamps)),
            promptId: Value(row?.promptId),
            promptStatus: Value(row?.promptStatus ?? 'none'),
            rerollUsed: Value(row?.rerollUsed ?? false),
          ),
        );
  }

  // ---------- weeks/<week>.json ----------

  Future<SyncDoc> _readWeek(String isoWeek) async {
    final week = await (_db.select(
      _db.weeks,
    )..where((w) => w.isoWeek.equals(isoWeek))).getSingleOrNull();
    final habits =
        await (_db.select(_db.weekHabits)
              ..where((r) => r.isoWeek.equals(isoWeek))
              ..orderBy([
                (r) => OrderingTerm(expression: r.sortOrder),
                (r) => OrderingTerm(expression: r.habitId),
              ]))
            .get();
    return SyncDoc(
      format: weekFormat,
      header: {'isoWeek': isoWeek},
      items: {
        if (week != null)
          'week': {
            'id': week.id,
            'top3': _json(week.top3, const <Object?>[]),
            'setupDoneAt': week.setupDoneAt?.toUtc().toIso8601String(),
            'reviewAnswers': _json(
              week.reviewAnswers,
              const <String, Object?>{},
            ),
            ..._meta(week.updatedAt, week.deviceId, week.deletedAt),
          },
        'weekHabits': [
          for (final r in habits)
            {
              'id': r.id,
              'habitId': r.habitId,
              'sortOrder': r.sortOrder,
              ..._meta(r.updatedAt, r.deviceId, r.deletedAt),
            },
        ],
      },
    );
  }

  Future<void> _writeWeek(String isoWeek, SyncDoc doc) async {
    final w = doc.single('week');
    if (w != null) {
      final row = await (_db.select(
        _db.weeks,
      )..where((r) => r.isoWeek.equals(isoWeek))).getSingleOrNull();
      final top3 = w['top3'], answers = w['reviewAnswers'];
      if ((row == null ||
              (w['updatedAt']! as String).compareTo(row.updatedAt) > 0) &&
          (top3 == null || top3 is List) &&
          (answers == null || answers is Map)) {
        await _db
            .into(_db.weeks)
            .insertOnConflictUpdate(
              WeeksCompanion.insert(
                id: row?.id ?? WeekRepository.weekId(isoWeek),
                updatedAt: w['updatedAt']! as String,
                deviceId: _device(w),
                deletedAt: Value(_date(w['deletedAt'])),
                isoWeek: isoWeek,
                top3: Value(jsonEncode(top3 ?? const [])),
                setupDoneAt: Value(_date(w['setupDoneAt'])),
                reviewAnswers: Value(jsonEncode(answers ?? const {})),
              ),
            );
      }
    }

    final items = doc.collection('weekHabits');
    final have = await _stamps(_db.weekHabits, items);
    for (final i in items) {
      if (!_newer(i, have)) continue;
      final habitId = i['habitId'];
      if (habitId is! String) continue;
      await _db
          .into(_db.weekHabits)
          .insertOnConflictUpdate(
            WeekHabitsCompanion.insert(
              id: i['id']! as String,
              updatedAt: i['updatedAt']! as String,
              deviceId: _device(i),
              deletedAt: Value(_date(i['deletedAt'])),
              isoWeek: isoWeek,
              habitId: habitId,
              sortOrder: Value(_int(i['sortOrder'], 0)),
            ),
          );
    }
  }

  // ---------- helpers ----------

  /// `updatedAt`, `deviceId` and `deletedAt` (always present, null when
  /// live, so a restore wins over an older delete's key).
  static Map<String, Object?> _meta(
    String updatedAt,
    String deviceId,
    DateTime? deletedAt,
  ) => {
    'updatedAt': updatedAt,
    'deviceId': deviceId,
    'deletedAt': deletedAt?.toUtc().toIso8601String(),
  };

  /// Local `updatedAt` of the rows with the ids of [items].
  Future<Map<String, String>> _stamps<T extends Table, R>(
    TableInfo<T, R> table,
    List<Item> items,
  ) async {
    final ids = [
      for (final i in items)
        if (i['id'] is String) i['id']! as String,
    ];
    if (ids.isEmpty) return const {};
    final out = <String, String>{};
    // SQLite allows 999 variables per statement by default.
    for (var s = 0; s < ids.length; s += 500) {
      final chunk = ids.sublist(s, (s + 500).clamp(0, ids.length));
      final rows = await _db
          .customSelect(
            'SELECT id, updated_at FROM ${table.actualTableName} '
            'WHERE id IN (${List.filled(chunk.length, '?').join(',')})',
            variables: [for (final id in chunk) Variable.withString(id)],
          )
          .get();
      for (final r in rows) {
        out[r.read<String>('id')] = r.read<String>('updated_at');
      }
    }
    return out;
  }

  static bool _newer(Item i, Map<String, String> have) {
    final id = i['id'], s = i['updatedAt'];
    if (id is! String || s is! String || Hlc.parse(s) == null) return false;
    final mine = have[id];
    return mine == null || s.compareTo(mine) > 0;
  }

  static String _device(Item i) =>
      _str(i['deviceId']) ??
      Hlc.parse(i['updatedAt']! as String)?.deviceId ??
      '?';

  static String? _str(Object? v) => v is String ? v : null;

  static int _int(Object? v, int fallback) => v is int ? v : fallback;

  static DateTime? _date(Object? v) =>
      v is String ? DateTime.tryParse(v)?.toLocal() : null;

  static Object? _json(String text, Object fallback) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return fallback;
    }
  }
}
