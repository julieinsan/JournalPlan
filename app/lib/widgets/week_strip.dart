import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../core/dates.dart';

/// Mon–Sun row across the top of the daily page. Today gets a teal ring;
/// the selected day gets a filled card.
///
/// With [showNav] false the previous/next-week arrows are left out, so the
/// days get the full width; place [WeekNavButtons] elsewhere instead
/// (the Today screen does this on phones).
class WeekStrip extends StatelessWidget {
  const WeekStrip({
    super.key,
    required this.today,
    required this.selected,
    required this.onSelect,
    this.showNav = true,
    this.openTodos = const {},
  });

  final DateTime today;

  /// Unfinished to-dos per date key; days with any get a small dot.
  final Map<String, int> openTodos;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;
  final bool showNav;

  @override
  Widget build(BuildContext context) {
    final days = isoWeekDays(selected);
    return Row(
      children: [
        if (showNav)
          WeekNavButton.previous(selected: selected, onSelect: onSelect),
        for (final d in days)
          Expanded(
            child: _DayCell(
              date: d,
              isToday: isSameDay(d, today),
              isSelected: isSameDay(d, selected),
              openTodos: openTodos[dateKey(d)] ?? 0,
              onTap: () => onSelect(d),
            ),
          ),
        if (showNav) WeekNavButton.next(selected: selected, onSelect: onSelect),
      ],
    );
  }
}

/// The two week arrows side by side, for layouts that put them outside
/// the strip.
class WeekNavButtons extends StatelessWidget {
  const WeekNavButtons({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      WeekNavButton.previous(selected: selected, onSelect: onSelect),
      WeekNavButton.next(selected: selected, onSelect: onSelect),
    ],
  );
}

/// Moves the selection one week back or forward.
class WeekNavButton extends StatelessWidget {
  const WeekNavButton._({
    required this.selected,
    required this.onSelect,
    required this.forward,
  });

  factory WeekNavButton.previous({
    required DateTime selected,
    required ValueChanged<DateTime> onSelect,
  }) => WeekNavButton._(selected: selected, onSelect: onSelect, forward: false);

  factory WeekNavButton.next({
    required DateTime selected,
    required ValueChanged<DateTime> onSelect,
  }) => WeekNavButton._(selected: selected, onSelect: onSelect, forward: true);

  final DateTime selected;
  final ValueChanged<DateTime> onSelect;
  final bool forward;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Icon(forward ? Icons.chevron_right : Icons.chevron_left),
    tooltip: forward ? 'Next week' : 'Previous week',
    color: context.jp.inkMuted,
    constraints: const BoxConstraints(
      minWidth: JpTokens.minTapTarget,
      minHeight: JpTokens.minTapTarget,
    ),
    // Calendar arithmetic, not Duration, so DST changes can't shift the day.
    onPressed: () => onSelect(
      DateTime(
        selected.year,
        selected.month,
        selected.day + (forward ? 7 : -7),
      ),
    ),
  );
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
    this.openTodos = 0,
  });

  final DateTime date;
  final bool isToday;
  final bool isSelected;
  final int openTodos;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final weekday = DateFormat.E().format(date);
    final label = DateFormat.yMMMMEEEEd().format(date);

    return Semantics(
      button: true,
      selected: isSelected,
      label: [
        isToday ? 'Today, $label' : label,
        if (openTodos > 0) '$openTodos open to-do${openTodos == 1 ? '' : 's'}',
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: InkWell(
          borderRadius: BorderRadius.circular(JpTokens.radius),
          onTap: onTap,
          child: AnimatedContainer(
            duration: JpTokens.motionShort,
            curve: JpTokens.motionCurve,
            constraints: const BoxConstraints(minHeight: 64),
            decoration: BoxDecoration(
              color: isSelected ? c.card : Colors.transparent,
              borderRadius: BorderRadius.circular(JpTokens.radius),
              border: Border.all(
                color: isToday
                    ? c.teal
                    : (isSelected ? c.hairline : Colors.transparent),
                width: isToday ? 2 : JpTokens.hairlineWidth,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(weekday, style: text.labelMedium),
                const SizedBox(height: 2),
                Text(
                  '${date.day}',
                  style: text.titleLarge?.copyWith(
                    fontFamily: JpFonts.serif,
                    color: c.ink,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 3),
                // Always laid out so the cell height doesn't jump.
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: openTodos > 0 ? c.inkMuted : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
