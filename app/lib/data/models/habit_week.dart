/// Habit scheduling and the weekly habit grid, as pure functions so they
/// can be tested without a database or widgets.
library;

import '../../core/dates.dart';
import '../db/database.dart';

/// All seven days: bit 0 = Monday … bit 6 = Sunday (`Habits.daysOfWeek`).
const int everyDay = 0x7F;
const int weekdays = 0x1F;
const int weekends = 0x60;

/// The most checks a habit can ask for in one day.
const int maxHabitTarget = 20;

/// The bit for [weekday] (`DateTime.monday` … `DateTime.sunday`).
int weekdayBit(int weekday) => 1 << (weekday - DateTime.monday);

/// Whether a habit with [daysOfWeek] is scheduled on [day].
bool isScheduledOn(int daysOfWeek, DateTime day) =>
    daysOfWeek & weekdayBit(day.weekday) != 0;

/// How many days a week [daysOfWeek] covers.
int daysPerWeek(int daysOfWeek) {
  var n = 0;
  for (var b = daysOfWeek & everyDay; b != 0; b >>= 1) {
    n += b & 1;
  }
  return n;
}

const _short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Every day", "Weekdays", "Weekends" or "Mon, Wed, Fri".
String describeDays(int daysOfWeek) {
  final m = daysOfWeek & everyDay;
  if (m == everyDay) return 'Every day';
  if (m == weekdays) return 'Weekdays';
  if (m == weekends) return 'Weekends';
  if (m == 0) return 'No days';
  return [
    for (var i = 0; i < 7; i++)
      if (m & (1 << i) != 0) _short[i],
  ].join(', ');
}

/// "once a day", "twice a day", "3 times a day".
String describeTarget(int target) => switch (target) {
  1 => 'once a day',
  2 => 'twice a day',
  _ => '$target times a day',
};

/// The local day a habit was created, read from its UUID v7 id (the first
/// 48 bits are the creation time in Unix milliseconds). Days before it
/// aren't scheduled, so a habit added on Thursday doesn't leave Monday to
/// Wednesday open in the grid. Null if the id isn't a v7 UUID.
DateTime? habitStartDay(String id) {
  final at = habitCreatedAt(id);
  return at == null ? null : dateOnly(at);
}

/// The moment a habit was created, read from its UUID v7 id; null if the
/// id isn't a v7 UUID.
DateTime? habitCreatedAt(String id) {
  final hex = id.replaceAll('-', '');
  if (hex.length != 32 || hex[12] != '7') return null;
  final ms = int.tryParse(hex.substring(0, 12), radix: 16);
  if (ms == null) return null;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

enum HabitCellState {
  /// Not scheduled that day (or before the habit existed).
  off,

  /// Scheduled, nothing checked yet.
  open,

  /// Scheduled, some checks but fewer than the target.
  partial,

  /// Scheduled and the target was reached.
  done,

  /// Not scheduled, but checked anyway. Shown, not counted.
  extra,
}

/// One habit on one day of the grid.
class HabitCell {
  const HabitCell({
    required this.day,
    required this.count,
    required this.target,
    required this.scheduled,
  });

  final DateTime day;
  final int count;
  final int target;
  final bool scheduled;

  bool get done => scheduled && count >= target;

  /// 0–1, how much of the target is checked.
  double get fraction => target <= 0 ? 0 : (count / target).clamp(0.0, 1.0);

  HabitCellState get state {
    if (!scheduled) {
      return count > 0 ? HabitCellState.extra : HabitCellState.off;
    }
    if (count >= target) return HabitCellState.done;
    return count > 0 ? HabitCellState.partial : HabitCellState.open;
  }
}

/// One habit across the week.
class HabitWeekRow {
  const HabitWeekRow(this.habit, this.cells);

  final Habit habit;

  /// Monday to Sunday.
  final List<HabitCell> cells;

  int get scheduled => cells.where((c) => c.scheduled).length;
  int get done => cells.where((c) => c.done).length;

  HabitCell cellOn(DateTime day) =>
      cells.firstWhere((c) => isSameDay(c.day, day));
}

/// The weekly habit grid for one ISO week.
class HabitWeek {
  const HabitWeek({
    required this.isoWeek,
    required this.days,
    required this.rows,
  });

  /// `2026-W49`.
  final String isoWeek;

  /// Monday to Sunday.
  final List<DateTime> days;
  final List<HabitWeekRow> rows;

  /// Scheduled cells in the week (the denominator of the completion %).
  int get scheduled => rows.fold(0, (n, r) => n + r.scheduled);

  /// Scheduled cells whose target was reached.
  int get done => rows.fold(0, (n, r) => n + r.done);

  /// Completion, 0–100, rounded; null when nothing is scheduled.
  int? get percent => scheduled == 0 ? null : (done * 100 / scheduled).round();

  /// Every scheduled cell is done (and there was at least one).
  bool get complete => scheduled > 0 && done == scheduled;

  HabitWeekRow? rowFor(String habitId) {
    for (final r in rows) {
      if (r.habit.id == habitId) return r;
    }
    return null;
  }
}

/// Builds the grid for the ISO week containing [day] from the week's
/// [habits] (in display order) and every check in that week. Checks of
/// habits not in [habits] are ignored; habits created after the week ended
/// are left out.
HabitWeek buildHabitWeek({
  required DateTime day,
  required List<Habit> habits,
  required List<HabitCheck> checks,
}) {
  final days = isoWeekDays(day);
  final counts = <String, int>{
    for (final c in checks)
      if (c.deletedAt == null) '${c.habitId}|${c.date}': c.count,
  };
  final rows = <HabitWeekRow>[];
  for (final h in habits) {
    final start = habitStartDay(h.id);
    if (start != null && start.isAfter(days.last)) continue;
    rows.add(
      HabitWeekRow(h, [
        for (final d in days)
          HabitCell(
            day: d,
            count: counts['${h.id}|${dateKey(d)}'] ?? 0,
            target: h.targetCount,
            scheduled:
                isScheduledOn(h.daysOfWeek, d) &&
                (start == null || !d.isBefore(start)),
          ),
      ]),
    );
  }
  return HabitWeek(isoWeek: isoWeekId(day), days: days, rows: rows);
}
