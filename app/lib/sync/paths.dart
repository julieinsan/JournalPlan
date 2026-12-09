/// Drive paths, relative to the `JournalPlan/` folder (PRODUCT-SPEC
/// "Data model and Drive layout"). The outbox stores these.
library;

/// `2026/days/2026-12-03.json` for the date key `2026-12-03`.
String dayFilePath(String dateKey) =>
    '${dateKey.substring(0, 4)}/days/$dateKey.json';

/// The habit library (and, later, reminder times and theme).
const String settingsFilePath = 'settings.json';

/// `2026/journal/2026-12-03.md` for the date key `2026-12-03`.
String journalFilePath(String dateKey) =>
    '${dateKey.substring(0, 4)}/journal/$dateKey.md';

/// `2026/journal/2026-12-03.conflict-1a2b3c4d.md`: a journal version kept
/// after a sync conflict, named after the first 8 characters of its id.
String journalConflictFilePath(String dateKey, String copyId) =>
    '${dateKey.substring(0, 4)}/journal/$dateKey.conflict-'
    '${copyId.replaceAll('-', '').substring(0, 8)}.md';

/// `2026/weeks/2026-W49.json` for the ISO week `2026-W49` (filed under the
/// ISO year, so `2027-W53`-style weeks stay with their own year).
String weekFilePath(String isoWeek) =>
    '${isoWeek.substring(0, 4)}/weeks/$isoWeek.json';

enum SyncFileKind { settings, day, week, journal, journalConflict }

/// What a synced file holds, read from its path.
class SyncPath {
  const SyncPath._(this.kind, this.path, this.key);

  final SyncFileKind kind;
  final String path;

  /// The date key, ISO week id, or '' for settings.
  final String key;

  /// The folder part of [path] (`2026/days`), '' for the root.
  String get folder {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i);
  }

  /// The file name part of [path].
  String get name => path.substring(path.lastIndexOf('/') + 1);

  static final _day = RegExp(r'^(\d{4})-\d{2}-\d{2}\.json$');
  static final _week = RegExp(r'^(\d{4})-W\d{2}\.json$');
  static final _journal = RegExp(r'^(\d{4})-\d{2}-\d{2}\.md$');
  static final _conflict = RegExp(
    r'^((\d{4})-\d{2}-\d{2})\.conflict-[0-9a-f]{8}\.md$',
  );

  /// Parses a path the app writes; null for anything else.
  static SyncPath? parse(String path) {
    if (path == settingsFilePath) {
      return const SyncPath._(SyncFileKind.settings, settingsFilePath, '');
    }
    final p = fromName(path.substring(path.lastIndexOf('/') + 1));
    return p != null && p.path == path ? p : null;
  }

  /// The path a file called [name] would have, if it is one the app
  /// writes; null otherwise (`devices/…`, stray files).
  static SyncPath? fromName(String name) {
    if (name == settingsFilePath) return parse(name);
    if (_day.matchAsPrefix(name) case final m?) {
      final date = name.substring(0, 10);
      return SyncPath._(SyncFileKind.day, '${m[1]}/days/$name', date);
    }
    if (_week.matchAsPrefix(name) case final m?) {
      final week = name.substring(0, 8);
      return SyncPath._(SyncFileKind.week, '${m[1]}/weeks/$name', week);
    }
    if (_journal.matchAsPrefix(name) case final m?) {
      final date = name.substring(0, 10);
      return SyncPath._(SyncFileKind.journal, '${m[1]}/journal/$name', date);
    }
    if (_conflict.matchAsPrefix(name) case final m?) {
      return SyncPath._(
        SyncFileKind.journalConflict,
        '${m[2]}/journal/$name',
        m[1]!,
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) => other is SyncPath && other.path == path;

  @override
  int get hashCode => path.hashCode;

  @override
  String toString() => path;
}
