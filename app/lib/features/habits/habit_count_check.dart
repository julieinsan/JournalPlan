import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// The one-tap check for a habit done more than once a day (target > 1).
/// A ring split into [target] segments fills with teal as checks are made;
/// once full it becomes a filled disc with a tick, like [InkCheckbox].
///
/// - Tap (or Space / Enter): one more; when full, back to none.
/// - Long-press or right-click: one fewer.
///
/// Screen readers hear "<label>, 2 of 3" and can increase or decrease.
class HabitCountCheck extends StatelessWidget {
  const HabitCountCheck({
    super.key,
    required this.count,
    required this.target,
    required this.semanticLabel,
    required this.onTap,
    required this.onUndoOne,
  });

  final int count;
  final int target;
  final String semanticLabel;
  final VoidCallback onTap;
  final VoidCallback onUndoOne;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final full = count >= target;
    final fraction = target == 0 ? 0.0 : (count / target).clamp(0.0, 1.0);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : JpTokens.motionMedium;

    return Semantics(
      label: semanticLabel,
      value: '$count of $target',
      checked: full,
      increasedValue: full ? null : '${count + 1} of $target',
      decreasedValue: count == 0 ? null : '${count - 1} of $target',
      onIncrease: full ? null : onTap,
      onDecrease: count == 0 ? null : onUndoOne,
      onTap: onTap,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: JpTokens.minTapTarget,
        child: InkResponse(
          radius: 20,
          onTap: onTap,
          onLongPress: count == 0 ? null : onUndoOne,
          onSecondaryTap: count == 0 ? null : onUndoOne,
          highlightShape: BoxShape.circle,
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fraction),
              duration: duration,
              curve: JpTokens.motionCurve,
              builder: (_, t, _) => CustomPaint(
                size: const Size.square(24),
                painter: _RingPainter(
                  fraction: t,
                  segments: target,
                  track: c.inkMuted,
                  fill: c.teal,
                  tick: c.paper,
                ),
                child: SizedBox.square(
                  dimension: 24,
                  child: full
                      ? null
                      : Center(
                          child: Text(
                            '$count',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: c.ink,
                              height: 1,
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.segments,
    required this.track,
    required this.fill,
    required this.tick,
  });

  final double fraction;
  final int segments;
  final Color track;
  final Color fill;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2;

    if (fraction >= 1) {
      canvas.drawCircle(center, r, Paint()..color = fill);
      final w = size.width;
      canvas.drawPath(
        Path()
          ..moveTo(w * 0.28, w * 0.52)
          ..lineTo(w * 0.44, w * 0.67)
          ..lineTo(w * 0.73, w * 0.36),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = tick,
      );
      return;
    }

    const stroke = 3.0;
    final rect = Rect.fromCircle(center: center, radius: r - stroke / 2);
    // Gaps between segments, unless there are too many to read.
    final gap = segments <= 10 ? 0.28 : 0.0;
    final seg = 2 * math.pi / segments;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = track;
    final fillPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt
      ..color = fill;

    final filled = fraction * segments;
    for (var i = 0; i < segments; i++) {
      final start = -math.pi / 2 + i * seg + gap / 2;
      final sweep = seg - gap;
      canvas.drawArc(rect, start, sweep, false, trackPaint);
      final part = (filled - i).clamp(0.0, 1.0);
      if (part > 0) canvas.drawArc(rect, start, sweep * part, false, fillPaint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction ||
      old.segments != segments ||
      old.track != track ||
      old.fill != fill ||
      old.tick != tick;
}
