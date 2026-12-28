import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix_dashboard_prototype/tokens.dart';

double ratio(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return math.max(x, y) / math.min(x, y);
}

void main() {
  for (final t in [Signal.darkTheme, Signal.lightTheme]) {
    final theme = t.dark ? 'dark' : 'light';
    test('$theme text meets 4.5:1 on every surface it uses', () {
      for (final (name, ink, surfaces) in [
        ('ink', t.ink1, [t.surface, t.panel, t.nav]),
        ('muted', t.muted, [t.surface, t.panel, t.nav, t.well]),
        ('well', t.wellInk, [t.well]),
        ('overdue', t.bad, [t.surface, t.panel]),
        ('due soon', t.warn, [t.surface, t.well]),
        ('button', t.onAccent, [t.action]),
      ]) {
        for (final s in surfaces) {
          expect(ratio(ink, s), greaterThanOrEqualTo(4.5), reason: '$name on $s');
        }
      }
      for (var i = 0; i < 3; i++) {
        expect(ratio(t.onCategories[i], t.categories[i]), greaterThanOrEqualTo(4.5), reason: 'category $i');
      }
    });

    test('$theme graphics meet 3:1', () {
      expect(ratio(t.onAccent, t.accent), greaterThanOrEqualTo(3), reason: 'Add icon');
      for (final c in [t.accent, t.action]) {
        expect(ratio(c, t.surface), greaterThanOrEqualTo(3));
        expect(ratio(c, t.well), greaterThanOrEqualTo(3));
      }
      for (final (i, c) in t.vehicles.indexed) {
        expect(ratio(c, t.surface), greaterThanOrEqualTo(3), reason: 'vehicle $i');
      }
    });
  }
}
