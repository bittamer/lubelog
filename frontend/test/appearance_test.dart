import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/signal.dart';

import 'support.dart';

double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

Color background(WidgetTester tester) => Theme.of(tester.element(find.byType(Scaffold))).scaffoldBackgroundColor;

void main() {
  for (final (name, signal) in [('dark', Signal.dark), ('light', Signal.light)]) {
    test('$name text and field outlines are legible', () {
      for (final ground in [signal.surface, signal.panel, signal.nav, signal.well]) {
        for (final ink in [signal.ink, signal.muted, signal.action, signal.bad, signal.warn]) {
          expect(contrast(ink, ground), greaterThanOrEqualTo(4.5), reason: '$ink on $ground');
        }
      }
      expect(contrast(signal.onAction, signal.action), greaterThanOrEqualTo(4.5));
      // The Add button carries an icon, which needs 3 to 1.
      expect(contrast(signal.onAction, signal.accent), greaterThanOrEqualTo(3));
      expect(contrast(Signal.onOver, Signal.over), greaterThanOrEqualTo(4.5));
      expect(contrast(Signal.onSoon, Signal.soon), greaterThanOrEqualTo(4.5));
    });
  }

  testWidgets('System follows the device and a choice overrides it', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await launch(tester, FakeServer(), theme: ThemeMode.system);
    expect(background(tester), Signal.light.surface);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(background(tester), Signal.dark.surface);

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(background(tester), Signal.light.surface);
  });
}
