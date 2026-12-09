import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../data/models/habit_week.dart';
import '../../data/models/week_plan.dart';
import '../../data/repositories/settings_repository.dart';
import '../../widgets/ink_checkbox.dart';
import '../habits/habit_editor.dart';
import '../habits/habit_grid.dart';
import 'creative_themes.dart';
import 'week_setup_flow.dart';

/// The guided weekly setup, about five minutes: look back at last week,
/// choose this week's habits, set the top 3, preview the creative themes.
///
/// Every change is saved as a draft on this device, so closing the screen
/// (or the app) halfway and coming back resumes at the same step. Only
/// Finish writes the week's plan; it then shows on the Today screen.
class WeekSetupScreen extends ConsumerStatefulWidget {
  const WeekSetupScreen({super.key, this.isoWeek});

  /// The week to plan, `2026-W50`; null (or not a week) for
  /// [setupTargetWeek] of today.
  final String? isoWeek;

  static const finishedMessage = 'planned. It shows on Today.';

  @override
  ConsumerState<WeekSetupScreen> createState() => _WeekSetupScreenState();
}

class _WeekSetupScreenState extends ConsumerState<WeekSetupScreen> {
  WeekSetupDraft? _draft;
  bool _saving = false;
  final _text = List.generate(priorityCount, (_) => TextEditingController());
  final _goal = List.generate(priorityCount, (_) => TextEditingController());

  SettingsRepository get _settings => ref.read(settingsRepositoryProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final c in [..._text, ..._goal]) {
      c.dispose();
    }
    super.dispose();
  }

  String _targetWeek() {
    final asked = widget.isoWeek;
    if (asked != null) {
      try {
        mondayOfIsoWeek(asked);
        return asked;
      } on FormatException {
        // Fall through to the usual week.
      }
    }
    return setupTargetWeek(ref.read(todayProvider));
  }

  /// Resumes this week's draft, or starts from what the week already has:
  /// its saved top 3, and the habits it would show now.
  Future<void> _load() async {
    final week = _targetWeek();
    var draft = WeekSetupDraft.fromJson(
      await _settings.getJson(SettingsRepository.weekSetupDraftKey),
    );
    if (draft?.isoWeek != week) {
      final saved = await ref.read(weekRepositoryProvider).week(week);
      final habits = await ref
          .read(habitRepositoryProvider)
          .loadWeekHabits(week);
      draft = WeekSetupDraft(
        isoWeek: week,
        habitIds: [for (final h in habits) h.id],
        priorities: decodePriorities(saved?.top3),
      );
    }
    if (!mounted) return;
    for (var i = 0; i < priorityCount; i++) {
      _text[i].text = draft!.priorities[i].text;
      _goal[i].text = draft.priorities[i].goal;
    }
    setState(() => _draft = draft);
  }

  /// Applies [change] to the current draft (not one captured at the last
  /// build, so two taps before a redraw both count) and saves it.
  void _edit(WeekSetupDraft Function(WeekSetupDraft) change) {
    final current = _draft;
    if (current != null) _update(change(current));
  }

  void _update(WeekSetupDraft next) {
    if (next == _draft) return;
    setState(() => _draft = next);
    unawaited(
      _settings.setJson(SettingsRepository.weekSetupDraftKey, next.toJson()),
    );
  }

  void _close() => context.go(Routes.today);

  Future<void> _finish() async {
    final draft = _draft!;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    // Read now: the snackbar outlives this screen.
    final selectDay = ref.read(selectedDateProvider.notifier);
    final library = ref.read(habitLibraryProvider).value ?? const [];
    final order = [
      for (final h in library)
        if (!h.archived) h.id,
    ];
    await ref
        .read(weekRepositoryProvider)
        .saveSetup(
          draft.isoWeek,
          habitIds: draft.chosenIn(order),
          priorities: draft.priorities,
        );
    await _settings.remove(SettingsRepository.weekSetupDraftKey);
    if (!mounted) return;
    final monday = mondayOfIsoWeek(draft.isoWeek);
    final today = ref.read(todayProvider);
    final later = monday.isAfter(today);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Week of ${DateFormat.MMMd().format(monday)} '
            '${WeekSetupScreen.finishedMessage}',
          ),
          action: later
              ? SnackBarAction(
                  label: 'Show',
                  onPressed: () => selectDay.select(monday),
                )
              : null,
        ),
      );
    context.go(Routes.today);
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final title = draft == null
        ? 'Weekly setup'
        : 'Plan the week of '
              '${DateFormat.MMMd().format(mondayOfIsoWeek(draft.isoWeek))}';

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('setup-close'),
          tooltip: 'Close. Your choices are kept.',
          onPressed: _close,
          icon: const Icon(Icons.close),
        ),
        title: Text(title),
      ),
      body: SafeArea(
        top: false,
        child: draft == null
            ? const SizedBox.shrink()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StepHeader(draft: draft),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 720),
                          child: KeyedSubtree(
                            key: ValueKey('step-${draft.step.name}'),
                            child: switch (draft.step) {
                              SetupStep.review => _ReviewStep(draft: draft),
                              SetupStep.habits => _HabitsStep(
                                draft: draft,
                                onEdit: _edit,
                              ),
                              SetupStep.priorities => _PrioritiesStep(
                                text: _text,
                                goal: _goal,
                                onChanged: (i, {text, goal}) => _edit(
                                  (d) =>
                                      d.setPriority(i, text: text, goal: goal),
                                ),
                              ),
                              SetupStep.themes => _ThemesStep(draft: draft),
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                  _BottomBar(
                    draft: draft,
                    saving: _saving,
                    onBack: () => _edit((d) => d.back()),
                    onNext: () => _edit((d) => d.next()),
                    onFinish: _finish,
                  ),
                ],
              ),
      ),
    );
  }
}

/// "Step 2 of 4 · Habits" over four short bars.
class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.draft});
  final WeekSetupDraft draft;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final total = SetupStep.values.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Row(
                  children: [
                    for (var i = 0; i < total; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: i <= draft.step.index ? c.teal : c.hairline,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(
                  'Step ${draft.stepNumber} of $total · ${draft.step.title}',
                  key: const Key('setup-step'),
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: c.inkMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.draft,
    required this.saving,
    required this.onBack,
    required this.onNext,
    required this.onFinish,
  });

  final WeekSetupDraft draft;
  final bool saving;
  final VoidCallback onBack;
  final VoidCallback onNext;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final size = Size(context.tapTarget * 2, context.tapTarget);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.hairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Row(
              children: [
                if (!draft.isFirstStep)
                  OutlinedButton(
                    key: const Key('setup-back'),
                    onPressed: saving ? null : onBack,
                    style: OutlinedButton.styleFrom(
                      minimumSize: size,
                      foregroundColor: c.ink,
                      visualDensity: VisualDensity.standard,
                    ),
                    child: const Text('Back'),
                  ),
                const Spacer(),
                draft.isLastStep
                    ? FilledButton(
                        key: const Key('setup-finish'),
                        onPressed: saving ? null : onFinish,
                        style: FilledButton.styleFrom(
                          minimumSize: size,
                          // Paper on teal is under 4.5:1; ink as on sign-in.
                          backgroundColor: c.ink,
                          foregroundColor: c.paper,
                          visualDensity: VisualDensity.standard,
                        ),
                        child: const Text('Finish'),
                      )
                    : FilledButton(
                        key: const Key('setup-next'),
                        onPressed: onNext,
                        style: FilledButton.styleFrom(
                          minimumSize: size,
                          // Paper on teal is under 4.5:1; ink as on sign-in.
                          backgroundColor: c.ink,
                          foregroundColor: c.paper,
                          visualDensity: VisualDensity.standard,
                        ),
                        child: const Text('Next'),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A step's heading and one line saying what it's for.
class _Intro extends StatelessWidget {
  const _Intro(this.title, this.subtitle);
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: text.headlineSmall),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: text.bodyMedium?.copyWith(color: context.jp.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    semanticContainer: false,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}

// ---------- step 1: look back ----------

class _ReviewStep extends ConsumerWidget {
  const _ReviewStep({required this.draft});
  final WeekSetupDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final today = ref.watch(todayProvider);
    final monday = mondayOfIsoWeek(draft.reviewWeek);
    final sunday = DateTime(monday.year, monday.month, monday.day + 6);
    final range =
        '${DateFormat.MMMd().format(monday)} – ${DateFormat.MMMd().format(sunday)}';
    final week = ref.watch(habitWeekProvider(dateKey(monday))).value;
    final open =
        ref
            .watch(
              stillOpenTodosProvider((
                today: dateKey(today),
                originThrough: dateKey(sunday),
              )),
            )
            .value ??
        const [];
    final repo = ref.read(todoRepositoryProvider);
    final muted = text.bodyMedium?.copyWith(color: c.inkMuted);
    final dayFmt = DateFormat.MMMEd();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Intro('How last week went', range),
        _Section(
          key: const Key('review-habits'),
          title: 'Habits',
          child: week == null
              ? const SizedBox(height: 24)
              : week.rows.isEmpty || week.percent == null
              ? Text('No habits were tracked that week.', style: muted)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      week.complete
                          ? 'Every habit, every day.'
                          : '${week.done} of ${week.scheduled} habit days '
                                'done · ${week.percent}%',
                      style: text.bodyLarge,
                    ),
                    const SizedBox(height: 12),
                    HabitGrid(week: week, today: today, selected: sunday),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        _Section(
          key: const Key('review-todos'),
          title: 'Still open',
          child: open.isEmpty
              ? Text('Nothing left open. A clean start.', style: muted)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'These move along with you; check off any that are '
                      'done.',
                      style: muted,
                    ),
                    const SizedBox(height: 8),
                    for (final t in open)
                      Row(
                        key: ValueKey('open-${t.id}'),
                        children: [
                          InkCheckbox(
                            value: false,
                            semanticLabel: t.body,
                            onChanged: (_) => repo.setDone(t.id, done: true),
                          ),
                          const SizedBox(width: 4),
                          Expanded(child: Text(t.body, style: text.bodyLarge)),
                          const SizedBox(width: 8),
                          Text(
                            'from ${dayFmt.format(DateTime.parse(t.carriedFrom ?? t.date))}',
                            style: text.bodySmall?.copyWith(color: c.inkMuted),
                          ),
                        ],
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

// ---------- step 2: habits ----------

class _HabitsStep extends ConsumerWidget {
  const _HabitsStep({required this.draft, required this.onEdit});
  final WeekSetupDraft draft;
  final void Function(WeekSetupDraft Function(WeekSetupDraft)) onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final library = [
      for (final h in ref.watch(habitLibraryProvider).value ?? const [])
        if (!h.archived) h,
    ];
    final chosen = library.where((h) => draft.isChosen(h.id)).length;
    final over = chosen > softHabitLimit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Intro(
          'Habits for this week',
          'Pick the ones to track. Five or fewer tends to stick.',
        ),
        Card(
          semanticContainer: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (library.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Text(
                      'Your habit library is empty. Add one, or go on '
                      'without habits this week.',
                      style: text.bodyMedium?.copyWith(color: c.inkMuted),
                    ),
                  ),
                for (final h in library)
                  CheckboxListTile(
                    key: ValueKey('setup-habit-${h.id}'),
                    value: draft.isChosen(h.id),
                    onChanged: (_) => onEdit((d) => d.toggleHabit(h.id)),
                    activeColor: c.teal,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(h.name),
                    subtitle: Text(
                      '${describeDays(h.daysOfWeek)}, '
                      '${describeTarget(h.targetCount)}',
                      style: text.bodySmall?.copyWith(color: c.inkMuted),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('setup-add-habit'),
                      onPressed: () => _add(context, ref),
                      style: TextButton.styleFrom(
                        foregroundColor: c.ink,
                        minimumSize: Size(context.tapTarget, context.tapTarget),
                        visualDensity: VisualDensity.standard,
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Add a habit'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Row(
            key: const Key('setup-habit-count'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (over) ...[
                Icon(Icons.info_outline, size: 18, color: c.coral),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  over
                      ? '$chosen chosen. More than $softHabitLimit can be '
                            'hard to keep up; you can still go ahead.'
                      : chosen == 0
                      ? 'None chosen.'
                      : '$chosen chosen.',
                  style: text.bodyMedium?.copyWith(
                    color: over ? c.ink : c.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Adds a habit to the library and chooses it for this week.
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final input = await showHabitEditor(context);
    if (input == null) return;
    final habit = await ref
        .read(habitRepositoryProvider)
        .add(
          input.name,
          daysOfWeek: input.daysOfWeek,
          targetCount: input.targetCount,
        );
    if (habit != null) {
      onEdit((d) => d.isChosen(habit.id) ? d : d.toggleHabit(habit.id));
    }
  }
}

// ---------- step 3: top 3 ----------

typedef _PriorityChanged = void Function(
  int index, {
  String? text,
  String? goal,
});

class _PrioritiesStep extends StatelessWidget {
  const _PrioritiesStep({
    required this.text,
    required this.goal,
    required this.onChanged,
  });

  final List<TextEditingController> text;
  final List<TextEditingController> goal;
  final _PriorityChanged onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final styles = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Intro(
          'Top 3 for the week',
          'What would make this a good week? Leave any you don’t need blank.',
        ),
        for (var i = 0; i < priorityCount; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          Card(
            semanticContainer: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: _Number(i + 1),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          key: Key('priority-$i'),
                          controller: text[i],
                          textInputAction: TextInputAction.next,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            labelText: 'Priority ${i + 1}',
                          ),
                          onChanged: (v) => onChanged(i, text: v),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: Key('priority-goal-$i'),
                          controller: goal[i],
                          textInputAction: i == priorityCount - 1
                              ? TextInputAction.done
                              : TextInputAction.next,
                          textCapitalization: TextCapitalization.sentences,
                          style: styles.bodyMedium,
                          decoration: const InputDecoration(
                            labelText: 'Goal it serves (optional)',
                          ),
                          onChanged: (v) => onChanged(i, goal: v),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          'Goals get their own page later; a few words is enough for now.',
          style: styles.bodySmall?.copyWith(color: c.inkMuted),
        ),
      ],
    );
  }
}

/// A priority's number in a small teal ring.
class _Number extends StatelessWidget {
  const _Number(this.n);
  final int n;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: c.teal, width: 1.5),
      ),
      child: Text(
        '$n',
        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: c.ink),
      ),
    );
  }
}

// ---------- step 4: creative themes ----------

class _ThemesStep extends StatelessWidget {
  const _ThemesStep({required this.draft});
  final WeekSetupDraft draft;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final days = isoWeekDays(mondayOfIsoWeek(draft.isoWeek));
    final dayFmt = DateFormat.E();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Intro(
          'This week’s creative themes',
          'One short prompt a day, from that day’s theme. The prompts, and '
              'swapping a theme, arrive in a later phase.',
        ),
        Card(
          semanticContainer: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                for (final (i, d) in days.indexed) ...[
                  if (i > 0) Divider(height: 1, color: c.hairline, indent: 16),
                  MergeSemantics(
                    child: Padding(
                      key: ValueKey('theme-${d.weekday}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 56,
                            child: Text(
                              '${dayFmt.format(d)} ${d.day}',
                              style: text.labelLarge?.copyWith(
                                color: c.inkMuted,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  themeFor(d.weekday).name,
                                  style: text.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'e.g. ${themeFor(d.weekday).example}',
                                  style: text.bodySmall?.copyWith(
                                    color: c.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
