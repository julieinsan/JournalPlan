import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../auth/auth_providers.dart';
import '../../auth/auth_service.dart';
import '../../core/dates.dart';
import '../habits/habit_card.dart';
import '../journal/journal_card.dart';
import '../todos/todo_card.dart';
import '../week_setup/priorities_card.dart';
import '../../widgets/week_strip.dart';

/// Width at which the daily page switches to two columns
/// (Mac and iPad landscape).
const double twoColumnBreakpoint = 900;

/// Below this width (phones) the week arrows move from the week strip to
/// the date heading, so the seven days get the full width.
const double compactBreakpoint = 600;

/// The daily page. M1.5: priorities, to-dos, habits, journal and mood are
/// live; the prompt still shows its empty state. On Sundays a card at the
/// top opens the weekly setup.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final selected = ref.watch(selectedDateProvider);
    final text = Theme.of(context).textTheme;

    final priorities = PrioritiesCard(date: selected);
    final todos = TodoCard(date: selected);
    final openTodos =
        ref.watch(openTodoCountsForWeekProvider(dateKey(selected))).value ??
        const {};
    final habits = HabitCard(date: selected);
    final prompt = const _Block(
      key: Key('block-prompt'),
      title: 'Creative prompt',
      empty: 'Prompts arrive in a later phase.',
      accent: _Accent.coral,
    );
    final journal = JournalCard(
      key: ValueKey('journal-${dateKey(selected)}'),
      date: selected,
    );

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= twoColumnBreakpoint;
            final compact = constraints.maxWidth < compactBreakpoint;
            final onSelect = ref.read(selectedDateProvider.notifier).select;
            const gap = SizedBox(height: 16, width: 16);
            final body = wide
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(children: [priorities, gap, todos]),
                          ),
                          gap,
                          Expanded(
                            child: Column(children: [habits, gap, prompt]),
                          ),
                        ],
                      ),
                      gap,
                      journal,
                    ],
                  )
                // Phone and iPad portrait: prompt and habits first.
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      prompt,
                      gap,
                      habits,
                      gap,
                      priorities,
                      gap,
                      todos,
                      gap,
                      journal,
                    ],
                  );

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: wide ? 32 : 16,
                vertical: 16,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      WeekStrip(
                        today: today,
                        selected: selected,
                        onSelect: onSelect,
                        showNav: !compact,
                        openTodos: openTodos,
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                // Phones: short weekday and a smaller size so
                                // the longest date ("Wed, September 30") fits
                                // beside the arrows; on other days the "go to
                                // today" button needs room too, so the month
                                // is short as well ("Wed, Sep 30"). It still
                                // wraps under large text sizes. Screen readers
                                // get the full date.
                                (compact
                                        ? DateFormat(
                                            isSameDay(selected, today)
                                                ? 'EEE, MMMM d'
                                                : 'EEE, MMM d',
                                          )
                                        : DateFormat.MMMMEEEEd())
                                    .format(selected),
                                semanticsLabel: DateFormat.MMMMEEEEd().format(
                                  selected,
                                ),
                                style: compact
                                    ? text.headlineSmall
                                    : text.headlineMedium,
                              ),
                            ),
                          ),
                          if (!isSameDay(selected, today))
                            compact
                                ? IconButton(
                                    onPressed: () => onSelect(today),
                                    tooltip: 'Go to today',
                                    color: context.jp.teal,
                                    icon: const Icon(Icons.today_outlined),
                                  )
                                : TextButton(
                                    onPressed: () => onSelect(today),
                                    style: TextButton.styleFrom(
                                      minimumSize: Size(
                                        context.tapTarget,
                                        context.tapTarget,
                                      ),
                                    ),
                                    child: const Text('Today'),
                                  ),
                          if (compact)
                            WeekNavButtons(
                              selected: selected,
                              onSelect: onSelect,
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (WeekSetupBanner.showsOn(today, selected))
                        const WeekSetupBanner(),
                      body,
                      const SizedBox(height: 8),
                      const _Footer(),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

enum _Accent { none, coral }

class _Block extends StatelessWidget {
  const _Block({
    super.key,
    required this.title,
    required this.empty,
    this.accent = _Accent.none,
  });

  final String title;
  final String empty;
  final _Accent accent;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final accentColor = switch (accent) {
      _Accent.coral => c.coral,
      _Accent.none => null,
    };

    return Card(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: 120, minWidth: double.infinity),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (accentColor != null) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(empty, style: text.bodyMedium?.copyWith(color: c.inkMuted)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Drive status and the way into Settings, kept quiet at the bottom.
class _Footer extends ConsumerWidget {
  const _Footer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final status = switch (ref.watch(authStateProvider)) {
      SignedIn(:final email) =>
        'Google Drive${email == null ? '' : ' · $email'}',
      _ => 'Offline: edits stay on this device',
    };
    return Row(
      children: [
        Expanded(
          child: Text(
            status,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: c.inkMuted),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton.icon(
          key: const Key('open-week-setup'),
          onPressed: () => context.go(Routes.weekSetup),
          icon: const Icon(Icons.event_note_outlined, size: 18),
          label: const Text('Weekly setup'),
          style: TextButton.styleFrom(
            foregroundColor: c.inkMuted,
            minimumSize: Size(context.tapTarget, context.tapTarget),
            visualDensity: VisualDensity.standard,
          ),
        ),
        TextButton.icon(
          onPressed: () => context.go(Routes.settings),
          icon: const Icon(Icons.settings_outlined, size: 18),
          label: const Text('Settings'),
          style: TextButton.styleFrom(
            foregroundColor: c.inkMuted,
            minimumSize: Size(context.tapTarget, context.tapTarget),
            // Desktop's compact density would shave 8 px off the minimum.
            visualDensity: VisualDensity.standard,
          ),
        ),
      ],
    );
  }
}
