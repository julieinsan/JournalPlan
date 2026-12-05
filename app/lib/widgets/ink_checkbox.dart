import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// The daily page's checkbox: checking it fills the box with teal like a
/// drop of ink spreading from the centre, then draws the tick.
/// Unchecking drains it the same way. With the system's reduce-motion
/// setting on, it switches instantly.
///
/// The box is 22 px inside a 44 px tap target (48 on Android). Space or Enter toggles it
/// when focused.
class InkCheckbox extends StatefulWidget {
  const InkCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.focusNode,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String semanticLabel;
  final FocusNode? focusNode;

  /// Fill + tick, end to end.
  static const duration = Duration(milliseconds: 250);

  @override
  State<InkCheckbox> createState() => InkCheckboxState();
}

class InkCheckboxState extends State<InkCheckbox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: InkCheckbox.duration,
    value: widget.value ? 1 : 0,
  );
  bool _focused = false;

  /// How full of ink the box is, 0–1.
  @visibleForTesting
  double get fill => _c.value;

  @override
  void didUpdateWidget(InkCheckbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    final target = widget.value ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = target;
    } else {
      _c.animateTo(target, curve: JpTokens.motionCurve);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    return Semantics(
      checked: widget.value,
      label: widget.semanticLabel,
      excludeSemantics: true,
      onTap: () => widget.onChanged(!widget.value),
      child: SizedBox.square(
        dimension: context.tapTarget,
        child: InkResponse(
          focusNode: widget.focusNode,
          radius: 20,
          onTap: () => widget.onChanged(!widget.value),
          onFocusChange: (f) => setState(() => _focused = f),
          highlightShape: BoxShape.circle,
          child: Center(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) => CustomPaint(
                size: const Size.square(22),
                painter: _InkPainter(
                  t: _c.value,
                  border: _focused ? c.teal : c.inkMuted,
                  borderWidth: _focused ? 2.5 : 1.5,
                  fill: c.teal,
                  tick: c.paper,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InkPainter extends CustomPainter {
  _InkPainter({
    required this.t,
    required this.border,
    required this.borderWidth,
    required this.fill,
    required this.tick,
  });

  final double t;
  final Color border;
  final double borderWidth;
  final Color fill;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final box = RRect.fromRectAndRadius(rect, const Radius.circular(6));

    // Ink: a circle from the centre that reaches the corners at t = 0.7.
    final spread = (t / 0.7).clamp(0.0, 1.0);
    if (spread > 0) {
      canvas.save();
      canvas.clipRRect(box);
      final maxR = size.width * math.sqrt2 / 2;
      canvas.drawCircle(
        rect.center,
        maxR * Curves.easeOut.transform(spread),
        Paint()..color = fill,
      );
      canvas.restore();
    }

    canvas.drawRRect(
      box.deflate(borderWidth / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..color = spread >= 1 ? fill : border,
    );

    // Tick: drawn from t = 0.4 to 1.
    final draw = ((t - 0.4) / 0.6).clamp(0.0, 1.0);
    if (draw > 0) {
      final w = size.width;
      final path = Path()
        ..moveTo(w * 0.26, w * 0.52)
        ..lineTo(w * 0.43, w * 0.68)
        ..lineTo(w * 0.75, w * 0.34);
      final metric = path.computeMetrics().first;
      canvas.drawPath(
        metric.extractPath(0, metric.length * draw),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = tick,
      );
    }
  }

  @override
  bool shouldRepaint(_InkPainter old) =>
      old.t != t ||
      old.border != border ||
      old.borderWidth != borderWidth ||
      old.fill != fill ||
      old.tick != tick;
}
