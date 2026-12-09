import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import 'week_setup_flow.dart';

/// The week's top 3 on the daily page, set in the weekly setup. The
/// current and the coming week can be planned from here; earlier weeks
/// just show what was set.
class PrioritiesCard extends ConsumerWidget {
  const PrioritiesCard({super.key, required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final today = ref.watch(todayProvider);
    final week = isoWeekId(date);
    final thisWeek = isoWeekId(today);
    final nextWeek = addIsoWeeks(thisWeek, 1);
    final canPlan = week == thisWeek || week == nextWeek;
    final priorities = ref.watch(weekPrioritiesProvider(week)).value;
    final title = switch (week) {
      _ when week == thisWeek => 'Top 3 this week',
      _ when week == nextWeek => 'Top 3 next week',
      _ => 'Top 3 that week',
    };
    final muted = text.bodyMedium?.copyWith(color: c.inkMuted);
    void plan() => context.go(Routes.weekSetupFor(week));

    final Widget body;
    if (priorities == null) {
      body = const SizedBox(height: 24);
    } else if (priorities.isEmpty) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            canPlan
                ? 'No priorities yet. The weekly setup takes about 5 minutes.'
                : week.compareTo(thisWeek) < 0
                ? 'No priorities were set that week.'
                : 'Not planned yet.',
            style: muted,
          ),
          if (canPlan) ...[
            const SizedBox(height: 4),
            TextButton.icon(
              key: const Key('priorities-plan'),
              onPressed: plan,
              style: TextButton.styleFrom(
                foregroundColor: c.ink,
                minimumSize: Size(context.tapTarget, context.tapTarget),
                // Desktop's compact density would shave 8 px off the minimum.
                visualDensity: VisualDensity.standard,
              ),
              icon: const Icon(Icons.event_note_outlined),
              label: Text(
                week == thisWeek ? 'Plan this week' : 'Plan next week',
              ),
            ),
          ],
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, p) in priorities.indexed)
            MergeSemantics(
              child: Padding(
                key: ValueKey('priority-row-$i'),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${i + 1}',
                        style: text.bodyLarge?.copyWith(
                          color: c.inkMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.text, style: text.bodyLarge),
                          if (p.goal.isNotEmpty)
                            Text(
                              'For: ${p.goal}',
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
      );
    }

    return Card(
      key: const Key('block-priorities'),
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
              SizedBox(
                height: context.tapTarget,
                child: Row(
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (canPlan && (priorities?.isNotEmpty ?? false))
                      IconButton(
                        key: const Key('priorities-edit'),
                        tooltip: 'Weekly setup',
                        onPressed: plan,
                        color: c.inkMuted,
                        icon: const Icon(Icons.edit_outlined, size: 20),
                      ),
                  ],
                ),
              ),
              Padding(padding: const EdgeInsets.only(right: 8), child: body),
            ],
          ),
        ),
      ),
    );
  }
}

/// On Sunday, until next week is planned: a quiet card at the top of the
/// daily page that opens (or resumes) the weekly setup.
class WeekSetupBanner extends ConsumerWidget {
  const WeekSetupBanner({super.key});

  /// Whether the banner belongs on the page for [selected].
  static bool showsOn(DateTime today, DateTime selected) =>
      today.weekday == DateTime.sunday && isSameDay(today, selected);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final today = ref.watch(todayProvider);
    final week = setupTargetWeek(today);
    final setUp = ref.watch(weekSetUpProvider(week)).value;
    if (setUp ?? true) return const SizedBox.shrink();
    final draft = ref.watch(weekSetupDraftProvider).value;
    final resume = draft?.isoWeek == week;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        key: const Key('week-setup-banner'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Icon(Icons.event_note_outlined, color: c.teal),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Plan next week',
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      resume
                          ? 'Pick up where you left off, at step '
                                '${draft!.stepNumber} of 4.'
                          : 'About 5 minutes: look back, choose habits, set '
                                'your top 3.',
                      style: text.bodyMedium?.copyWith(color: c.inkMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                key: const Key('week-setup-start'),
                onPressed: () => context.go(Routes.weekSetupFor(week)),
                style: FilledButton.styleFrom(
                  minimumSize: Size(context.tapTarget, context.tapTarget),
                  visualDensity: VisualDensity.standard,
                  // Paper on teal is under 4.5:1; ink as on sign-in.
                  backgroundColor: c.ink,
                  foregroundColor: c.paper,
                ),
                child: Text(resume ? 'Resume' : 'Start'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
