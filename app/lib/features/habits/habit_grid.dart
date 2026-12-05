import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../data/models/habit_week.dart';

/// The weekly habit grid: one row per habit, Monday to Sunday. Display
/// only; checks are made in the list above it. Each row reads to a screen
/// reader as "Read: 3 of 5 days done".
///
/// Cells: a filled teal dot when the day's target was reached, a partly
/// filled ring for some checks, an empty ring for a scheduled day still
/// open (fainter for days still to come), a small dot for a day off.
class HabitGrid extends StatelessWidget {
  const HabitGrid({
    super.key,
    required this.week,
    required this.today,
    required this.selected,
  });

  final HabitWeek week;
  final DateTime today;
  final DateTime selected;

  static const double cell = 26;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final letters = DateFormat.E();

    return Column(
      key: const Key('habit-grid'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Row(
            children: [
              const Spacer(),
              for (final d in week.days)
                SizedBox(
                  width: cell,
                  child: Text(
                    letters.format(d).substring(0, 1),
                    textAlign: TextAlign.center,
                    style: text.labelSmall?.copyWith(
                      color: isSameDay(d, selected) ? c.ink : c.inkMuted,
                      fontWeight: isSameDay(d, selected)
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        for (final row in week.rows)
          Semantics(
            label:
                '${row.habit.name}: ${row.done} of ${row.scheduled} '
                '${row.scheduled == 1 ? 'day' : 'days'} done this week',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.habit.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: c.ink),
                    ),
                  ),
                  for (final cellData in row.cells)
                    SizedBox(
                      width: cell,
                      height: 22,
                      child: Center(
                        child: CustomPaint(
                          size: const Size.square(14),
                          painter: _CellPainter(
                            state: cellData.state,
                            fraction: cellData.fraction,
                            upcoming: cellData.day.isAfter(today),
                            selected: isSameDay(cellData.day, selected),
                            colors: c,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CellPainter extends CustomPainter {
  _CellPainter({
    required this.state,
    required this.fraction,
    required this.upcoming,
    required this.selected,
    required this.colors,
  });

  final HabitCellState state;
  final double fraction;
  final bool upcoming;
  final bool selected;
  final JpColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 2 : 1.5;

    switch (state) {
      case HabitCellState.off:
        canvas.drawCircle(center, 1.5, Paint()..color = colors.hairline);
      case HabitCellState.open:
        canvas.drawCircle(
          center,
          r - 1,
          ring
            ..color = upcoming && !selected ? colors.hairline : colors.inkMuted,
        );
      case HabitCellState.partial:
        canvas.drawCircle(center, r - 1, ring..color = colors.inkMuted);
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: r - 1),
          -math.pi / 2,
          2 * math.pi * fraction,
          true,
          Paint()..color = colors.teal,
        );
      case HabitCellState.done:
        canvas.drawCircle(center, r, Paint()..color = colors.teal);
      case HabitCellState.extra:
        canvas.drawCircle(center, r * 0.55, Paint()..color = colors.teal);
    }
  }

  @override
  bool shouldRepaint(_CellPainter old) =>
      old.state != state ||
      old.fraction != fraction ||
      old.upcoming != upcoming ||
      old.selected != selected ||
      old.colors != colors;
}
