import 'package:drift/drift.dart';

/// Columns every synced entity carries (BUILD-PLAN §2.1).
///
/// - [id]: UUID v7.
/// - [updatedAt]: hybrid logical clock string; compared as text.
/// - [deviceId]: which device made the last edit.
/// - [deletedAt]: tombstone; non-null means deleted.
mixin SyncedColumns on Table {
  TextColumn get id => text()();
  TextColumn get updatedAt => text()();
  TextColumn get deviceId => text()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

// ---------- Planning ----------

class Habits extends Table with SyncedColumns {
  TextColumn get name => text()();

  /// Bit 0 = Monday … bit 6 = Sunday.
  IntColumn get daysOfWeek => integer().withDefault(const Constant(0x7F))();
  IntColumn get targetCount => integer().withDefault(const Constant(1))();

  /// Free-text goal link until Phase 5 adds real goals.
  TextColumn get goalId => text().nullable()();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

class Weeks extends Table with SyncedColumns {
  /// `2026-W49`
  TextColumn get isoWeek => text().unique()();

  /// JSON list of up to three `{text, goal}`; `goal` is free text (or
  /// null) until Phase 5 adds real goals and links them by id.
  TextColumn get top3 => text().withDefault(const Constant('[]'))();

  /// When the weekly setup for this week was last finished; null if it
  /// never was (schema v2). Habits added to the library after this moment
  /// join the week's chosen habits.
  DateTimeColumn get setupDoneAt => dateTime().nullable()();

  /// JSON object of review answers.
  TextColumn get reviewAnswers => text().withDefault(const Constant('{}'))();
}

class WeekHabits extends Table with SyncedColumns {
  TextColumn get isoWeek => text()();
  TextColumn get habitId => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

// ---------- Daily ----------

class Days extends Table with SyncedColumns {
  /// `2026-12-03`
  TextColumn get date => text().unique()();
  IntColumn get mood => integer().nullable()();
  TextColumn get gratitude => text().nullable()();
  TextColumn get promptId => text().nullable()();
  TextColumn get promptStatus => text().withDefault(const Constant('none'))();
  BoolColumn get rerollUsed => boolean().withDefault(const Constant(false))();

  /// JSON object: field name → HLC stamp of that field's last edit, e.g.
  /// `{"mood": "2026-12-03T…-mac-1a2b"}` (schema v3). Sync merges mood and
  /// gratitude separately, so a mood set on the phone and a gratitude line
  /// typed on the Mac both survive. Null on rows from before v3: every
  /// field then counts as stamped with [updatedAt].
  TextColumn get fieldStamps => text().nullable()();
}

class Todos extends Table with SyncedColumns {
  TextColumn get date => text()();
  TextColumn get body => text().named('text')();
  BoolColumn get done => boolean().withDefault(const Constant(false))();
  TextColumn get dueDate => text().nullable()();
  TextColumn get carriedFrom => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

class HabitChecks extends Table with SyncedColumns {
  TextColumn get date => text()();
  TextColumn get habitId => text()();
  IntColumn get count => integer().withDefault(const Constant(1))();
}

class JournalEntries extends Table with SyncedColumns {
  TextColumn get date => text()();
  TextColumn get bodyMarkdown => text().withDefault(const Constant(''))();

  /// Set on a copy kept after a journal conflict (id of the winning entry).
  TextColumn get conflictOf => text().nullable()();
}

class AudioClips extends Table with SyncedColumns {
  TextColumn get date => text()();
  TextColumn get path => text()();
  IntColumn get durationMs => integer()();
  TextColumn get transcript => text().withDefault(const Constant(''))();

  /// `live`, `device` or `whisper`.
  TextColumn get transcriptSource =>
      text().withDefault(const Constant('live'))();
  BoolColumn get editedByUser => boolean().withDefault(const Constant(false))();
  TextColumn get driveFileId => text().nullable()();
}

// ---------- Local-only ----------

class Settings extends Table {
  TextColumn get key => text()();

  /// JSON value.
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

class Outbox extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Drive path relative to `JournalPlan/`, e.g. `2026/days/2026-12-03.json`.
  TextColumn get filePath => text().unique()();
  DateTimeColumn get enqueuedAt => dateTime()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();

  /// Bumped every time the file is queued again (schema v3). The sync
  /// engine removes the row only if this is unchanged since it read the
  /// file's contents, so an edit made during an upload is not dropped.
  IntColumn get version => integer().withDefault(const Constant(0))();
}

class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

class DriveFiles extends Table {
  TextColumn get path => text()();
  TextColumn get driveFileId => text()();
  TextColumn get headRevisionId => text().nullable()();
  TextColumn get md5 => text().nullable()();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();

  /// The file's text at [headRevisionId], as last downloaded or uploaded
  /// (schema v3). The base for journal conflict detection, and where
  /// fields written by newer builds are kept between syncs.
  TextColumn get content => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {path};
}
