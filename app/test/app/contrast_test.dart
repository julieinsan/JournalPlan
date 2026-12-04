import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/app/theme.dart';
import 'package:material_ui/material_ui.dart';

/// WCAG 2.x relative luminance and contrast ratio.
double _channel(double c) =>
    c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double luminance(Color c) =>
    0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b);

double contrast(Color a, Color b) {
  final la = luminance(a), lb = luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  test('contrast formula sanity: black on white is 21:1', () {
    expect(
      contrast(const Color(0xFF000000), const Color(0xFFFFFFFF)),
      closeTo(21, 0.01),
    );
  });

  for (final (name, c) in [
    ('light', JpColors.light),
    ('dark', JpColors.dark),
  ]) {
    group('$name theme', () {
      final backgrounds = {'paper': c.paper, 'card': c.card};
      final textTokens = {'ink': c.ink, 'inkMuted': c.inkMuted};
      // Accents are used for rings, dots and fills, not text: WCAG 1.4.11
      // asks ≥ 3:1 for non-text UI.
      final accents = {'teal': c.teal, 'coral': c.coral};

      for (final bg in backgrounds.entries) {
        for (final fg in textTokens.entries) {
          test('${fg.key} on ${bg.key} ≥ 4.5:1', () {
            expect(contrast(fg.value, bg.value), greaterThanOrEqualTo(4.5));
          });
        }
        for (final fg in accents.entries) {
          test('${fg.key} on ${bg.key} ≥ 3:1 (non-text)', () {
            expect(contrast(fg.value, bg.value), greaterThanOrEqualTo(3.0));
          });
        }
      }
    });
  }
}
