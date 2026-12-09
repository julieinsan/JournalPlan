import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../data/models/habit_week.dart';
import '../../data/repositories/settings_repository.dart';
import '../../widgets/ink_checkbox.dart';
import 'habit_count_check.dart';
import 'habit_editor.dart';
import 'habit_grid.dart';

/// The habit block of the daily page for [date]: one-tap checks for the
/// habits scheduled that day, then the week's grid.
///
/// Today and earlier days can be checked (so yesterday can be caught up);
/// days still to come can't. When a check completes the week's grid, a
/// soft chime plays (unless muted in Settings) and a quiet snackbar says so.
class HabitCard extends ConsumerWidget {
  const HabitCard({super.key, required this.date});

  final DateTime date;

  static const completeMessage = 'Week complete: every habit, every day.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final today = ref.watch(todayProvider);
    final key = dateKey(date);
    final week = ref.watch(habitWeekProvider(key)).value;
    final library = ref.watch(habitLibraryProvider).value;
    final upcoming = date.isAfter(today);

    final rows = [
      if (week != null)
        for (final r in week.rows)
          if (r.cellOn(date).scheduled) r,
    ];

    final Widget body;
    if (week == null) {
      body = const SizedBox(height: 24);
    } else if (week.rows.isEmpty) {
      final hasActive = library?.any((h) => !h.archived) ?? false;
      final hasArchived = library?.isNotEmpty ?? false;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasActive
                ? 'No habits chosen for this week. Add one, or pick some in '
                      'the weekly setup.'
                : hasArchived
                ? 'No active habits. Restore one in Settings or add a new one.'
                : 'No habits yet. Add one to start this week’s grid.',
            style: text.bodyMedium?.copyWith(color: c.inkMuted),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            key: const Key('habit-add'),
            onPressed: () => _addHabit(context, ref),
            style: TextButton.styleFrom(foregroundColor: c.ink),
            icon: const Icon(Icons.add),
            label: const Text('Add a habit'),
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (upcoming)
            _note(context, 'Checks open on the day.')
          else if (rows.isEmpty)
            _note(
              context,
              isSameDay(date, today)
                  ? 'Nothing scheduled today.'
                  : 'Nothing was scheduled this day.',
            )
          else
            for (final r in rows) _row(context, ref, r, key),
          const SizedBox(height: 12),
          Divider(height: 1, color: c.hairline),
          const SizedBox(height: 10),
          HabitGrid(week: week, today: today, selected: date),
        ],
      );
    }

    return Card(
      key: const Key('block-habits'),
      // Each check and grid row is its own screen-reader stop.
      semanticContainer: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: 120,
          minWidth: double.infinity,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: c.teal,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    header: true,
                    child: Text(
                      'Habits',
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (week != null && week.percent != null)
                    _Progress(week: week),
                  IconButton(
                    tooltip: 'Edit habits',
                    onPressed: () => context.go(Routes.settings),
                    color: c.inkMuted,
                    icon: const Icon(Icons.tune, size: 20),
                  ),
                ],
              ),
              Padding(padding: const EdgeInsets.only(right: 8), child: body),
            ],
          ),
        ),
      ),
    );
  }

  Widget _note(BuildContext context, String s) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      s,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: context.jp.inkMuted),
    ),
  );

  Widget _row(BuildContext context, WidgetRef ref, HabitWeekRow r, String key) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final h = r.habit;
    final cell = r.cellOn(date);
    final repo = ref.read(habitRepositoryProvider);
    final multi = h.targetCount > 1;

    return Row(
      key: ValueKey('habit-row-${h.id}'),
      children: [
        if (multi)
          HabitCountCheck(
            count: cell.count,
            target: h.targetCount,
            semanticLabel: h.name,
            onTap: () => _apply(context, ref, repo.tap(h.id, key)),
            onUndoOne: () => _apply(context, ref, repo.undoOne(h.id, key)),
          )
        else
          InkCheckbox(
            value: cell.done,
            semanticLabel: h.name,
            onChanged: (_) => _apply(context, ref, repo.tap(h.id, key)),
          ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            h.name,
            style: text.bodyLarge?.copyWith(
              color: cell.done ? c.inkMuted : c.ink,
            ),
          ),
        ),
        if (multi)
          ExcludeSemantics(
            child: Text(
              '${cell.count} of ${h.targetCount}',
              style: text.bodySmall,
            ),
          ),
      ],
    );
  }

  /// Runs a check; if it completed the week, chimes and says so.
  Future<void> _apply(
    BuildContext context,
    WidgetRef ref,
    Future<bool> write,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final completed = await write;
    if (!completed) return;
    final chimeOn = await ref
        .read(settingsRepositoryProvider)
        .getBool(SettingsRepository.weekChimeKey, fallback: true);
    if (chimeOn) unawaited(ref.read(chimeProvider).play());
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(completeMessage)));
  }

  Future<void> _addHabit(BuildContext context, WidgetRef ref) async {
    final draft = await showHabitEditor(context);
    if (draft == null) return;
    await ref
        .read(habitRepositoryProvider)
        .add(
          draft.name,
          daysOfWeek: draft.daysOfWeek,
          targetCount: draft.targetCount,
        );
  }
}

/// "9 of 14 · 64%", or a tick and "Week complete".
class _Progress extends StatelessWidget {
  const _Progress({required this.week});
  final HabitWeek week;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final small = Theme.of(context).textTheme.bodySmall;
    if (week.complete) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle, size: 16, color: c.teal),
          const SizedBox(width: 4),
          Text('Week complete', style: small),
        ],
      );
    }
    return Semantics(
      label:
          '${week.done} of ${week.scheduled} habit days done this week, '
          '${week.percent} percent',
      excludeSemantics: true,
      child: Text(
        '${week.done} of ${week.scheduled} · ${week.percent}%',
        key: const Key('habit-progress'),
        style: small,
      ),
    );
  }
}
