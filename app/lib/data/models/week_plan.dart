/// The plan for one ISO week made in the weekly setup: its top 3
/// priorities and its habits. Pure functions, tested without a database.
library;

import 'dart:convert';

import '../db/database.dart';
import 'habit_week.dart';

/// How many priorities a week has.
const int priorityCount = 3;

/// Suggested most habits for one week (a warning past it, never a block).
const int softHabitLimit = 5;

/// One of the week's top 3. [goal] is free text until Phase 5 adds goals.
class Priority {
  const Priority(this.text, {this.goal = ''});

  final String text;
  final String goal;

  bool get isEmpty => text.trim().isEmpty;

  Priority copyWith({String? text, String? goal}) =>
      Priority(text ?? this.text, goal: goal ?? this.goal);

  Map<String, Object?> toJson() => {
    'text': text,
    'goal': goal.isEmpty ? null : goal,
  };

  /// Null for anything that isn't a `{text, goal?}` object.
  static Priority? fromJson(Object? json) {
    if (json is! Map) return null;
    final text = json['text'];
    final goal = json['goal'];
    if (text is! String) return null;
    return Priority(text, goal: goal is String ? goal : '');
  }

  @override
  bool operator ==(Object other) =>
      other is Priority && other.text == text && other.goal == goal;

  @override
  int get hashCode => Object.hash(text, goal);

  @override
  String toString() => 'Priority($text, goal: $goal)';
}

/// Reads `weeks.top3`. Bad JSON or bad entries are skipped, not fatal: the
/// file may have been edited by hand in Drive.
List<Priority> decodePriorities(String? json) {
  if (json == null || json.isEmpty) return const [];
  try {
    final list = jsonDecode(json);
    if (list is! List) return const [];
    return [
      for (final e in list)
        if (Priority.fromJson(e) case final p? when !p.isEmpty) p,
    ];
  } on FormatException {
    return const [];
  }
}

/// Writes `weeks.top3`: trimmed, blanks left out, at most three.
String encodePriorities(Iterable<Priority> priorities) => jsonEncode([
  for (final p
      in priorities
          .map((p) => Priority(p.text.trim(), goal: p.goal.trim()))
          .where((p) => !p.isEmpty)
          .take(priorityCount))
    p.toJson(),
]);

/// The habits chosen in the most recent weekly setup at or before some
/// week: that setup's week, when it was finished, and the chosen habit ids
/// in order.
class WeekSelection {
  const WeekSelection({
    required this.isoWeek,
    required this.setupAt,
    required this.habitIds,
  });

  final String isoWeek;
  final DateTime setupAt;
  final List<String> habitIds;
}

/// The habits a week shows, in order, from the [active] library (not
/// archived or deleted, in library order) and the [selection] that applies
/// to the week:
///
/// - No setup yet (at or before this week): every active habit, as before
///   weekly setup existed.
/// - Otherwise the chosen habits that are still active, in the chosen
///   order, then any habit added to the library after that setup (a habit
///   added mid-week shows up at once and is kept or dropped at the next
///   setup). A habit left out stays out until a setup picks it again.
///
/// A week with no setup of its own keeps the last one's choice, so a
/// missed Sunday doesn't empty the grid.
List<Habit> weekHabitList({
  required List<Habit> active,
  WeekSelection? selection,
}) {
  if (selection == null) return active;
  final byId = {for (final h in active) h.id: h};
  final chosen = selection.habitIds.toSet();
  return [
    for (final id in selection.habitIds) ?byId[id],
    for (final h in active)
      if (!chosen.contains(h.id) &&
          (habitCreatedAt(h.id)?.isAfter(selection.setupAt) ?? false))
        h,
  ];
}
