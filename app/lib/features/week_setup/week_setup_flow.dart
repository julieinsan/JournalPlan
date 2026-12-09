/// The weekly setup as a pure state machine: which step is showing and
/// what has been chosen so far. Saved as JSON after every change so the
/// setup can be resumed halfway, even after the app is closed.
library;

import '../../core/dates.dart';
import '../../data/models/week_plan.dart';

/// The four steps, in order (PRODUCT-SPEC "Weekly setup").
enum SetupStep {
  review('Look back'),
  habits('Habits'),
  priorities('Top 3'),
  themes('Creative themes');

  const SetupStep(this.title);
  final String title;
}

/// The week a setup started today is for: on Sunday the coming week, on
/// any other day the current one (so a missed Sunday can be caught up).
String setupTargetWeek(DateTime today) =>
    isoWeekId(DateTime(today.year, today.month, today.day + 1));

/// One weekly setup in progress. Immutable; every change returns a copy.
class WeekSetupDraft {
  WeekSetupDraft({
    required this.isoWeek,
    this.step = SetupStep.review,
    List<String> habitIds = const [],
    List<Priority> priorities = const [],
  }) : habitIds = List.unmodifiable(habitIds.toSet()),
       priorities = List.unmodifiable([
         for (var i = 0; i < priorityCount; i++)
           i < priorities.length ? priorities[i] : const Priority(''),
       ]);

  /// The week being planned, `2026-W50`.
  final String isoWeek;
  final SetupStep step;

  /// The habits chosen so far, in the order chosen.
  final List<String> habitIds;

  /// Always [priorityCount] entries; unused ones are blank.
  final List<Priority> priorities;

  /// The week before [isoWeek], reviewed in the first step.
  String get reviewWeek => addIsoWeeks(isoWeek, -1);

  bool get isFirstStep => step.index == 0;
  bool get isLastStep => step.index == SetupStep.values.length - 1;

  /// "Step 2 of 4".
  int get stepNumber => step.index + 1;

  /// More habits chosen than the suggested limit. A warning, never a block.
  bool get overHabitLimit => habitIds.length > softHabitLimit;

  /// The next step; the last step stays put (finishing is the caller's).
  WeekSetupDraft next() =>
      isLastStep ? this : _copy(step: SetupStep.values[step.index + 1]);

  /// The step before; the first step stays put (leaving is the caller's).
  WeekSetupDraft back() =>
      isFirstStep ? this : _copy(step: SetupStep.values[step.index - 1]);

  WeekSetupDraft goTo(SetupStep s) => _copy(step: s);

  bool isChosen(String habitId) => habitIds.contains(habitId);

  /// Adds [habitId] at the end, or takes it out.
  WeekSetupDraft toggleHabit(String habitId) => _copy(
    habitIds: isChosen(habitId)
        ? [...habitIds.where((id) => id != habitId)]
        : [...habitIds, habitId],
  );

  WeekSetupDraft setPriority(int index, {String? text, String? goal}) {
    if (index < 0 || index >= priorityCount) {
      throw RangeError.range(index, 0, priorityCount - 1, 'index');
    }
    final list = [...priorities];
    list[index] = list[index].copyWith(text: text, goal: goal);
    return _copy(priorities: list);
  }

  /// The chosen habits in [libraryOrder] that still exist, for saving.
  List<String> chosenIn(List<String> libraryOrder) => [
    for (final id in libraryOrder)
      if (isChosen(id)) id,
  ];

  WeekSetupDraft _copy({
    SetupStep? step,
    List<String>? habitIds,
    List<Priority>? priorities,
  }) => WeekSetupDraft(
    isoWeek: isoWeek,
    step: step ?? this.step,
    habitIds: habitIds ?? this.habitIds,
    priorities: priorities ?? this.priorities,
  );

  Map<String, Object?> toJson() => {
    'version': 1,
    'isoWeek': isoWeek,
    'step': step.name,
    'habitIds': habitIds,
    'priorities': [
      for (final p in priorities) {'text': p.text, 'goal': p.goal},
    ],
  };

  /// A saved draft, or null if [json] isn't one (missing, from a newer
  /// build, or damaged). An unknown step resumes at the first.
  static WeekSetupDraft? fromJson(Object? json) {
    if (json is! Map || json['version'] != 1) return null;
    final week = json['isoWeek'];
    if (week is! String) return null;
    try {
      mondayOfIsoWeek(week);
    } on FormatException {
      return null;
    }
    final ids = json['habitIds'];
    final ps = json['priorities'];
    return WeekSetupDraft(
      isoWeek: week,
      step: SetupStep.values.firstWhere(
        (s) => s.name == json['step'],
        orElse: () => SetupStep.review,
      ),
      habitIds: ids is List ? [...ids.whereType<String>()] : const [],
      priorities: ps is List
          ? [for (final p in ps) Priority.fromJson(p) ?? const Priority('')]
          : const [],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WeekSetupDraft &&
      other.isoWeek == isoWeek &&
      other.step == step &&
      _listEq(other.habitIds, habitIds) &&
      _listEq(other.priorities, priorities);

  @override
  int get hashCode => Object.hash(
    isoWeek,
    step,
    Object.hashAll(habitIds),
    Object.hashAll(priorities),
  );
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
