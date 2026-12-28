import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix_dashboard_prototype/instruments.dart';
import 'package:odometrix_dashboard_prototype/shell.dart';

import 'support.dart';

/// Every supported state at narrow, common and wide sizes. Flutter reports any
/// overflow as an exception, which fails the test.
void layoutTests(List<double> widths) {
  setUpAll(loadFonts);

  const states = [
    {'theme': 'dark'},
    {'theme': 'light', 'vehicle': 'xsr'},
    {'theme': 'dark', 'vehicle': 'avanza'},
    {'theme': 'light', 'vehicle': 'vario'},
    {'theme': 'light', 'data': 'sparse'},
    {'theme': 'dark', 'data': 'failed'},
  ];
  for (final width in widths) {
    for (final text in [1.0, 1.3, 2.0]) {
      testWidgets('no overflow at ${width.round()} px and ${text}x text', (tester) async {
        for (final options in states) {
          await open(tester, options: options, size: Size(width, width == 844 ? 390 : 844), text: text);
          expect(tester.takeException(), isNull, reason: '$options');
          for (final label in ['Add', 'Prototype settings']) {
            await tester.tap(find.bySemanticsLabel(label), warnIfMissed: false);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$options $label');
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          }
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  }

  for (final width in widths) {
    testWidgets('nothing collides or clips at ${width.round()} px', (tester) async {
      await open(tester, size: Size(width, 1900));
      final app = tester.getRect(find.byType(Shell));
      final spent = tester.getRect(find.text('Spent, Rp'));
      final reading = tester.getRect(find.text('Rp 3.064.000'));
      final change = tester.getRect(find.text('+32% vs 1–28 Nov'));
      expect(spent.right, lessThanOrEqualTo(app.right - 15), reason: 'table fits');
      // The calendar caption is painted at 209 of the dial's 226 units.
      final dial = tester.getRect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is MonthDial));
      expect(change.bottom, lessThan(dial.top + dial.height * 197 / 226), reason: 'reading clears the caption');
      expect(reading.center.dx, closeTo(dial.center.dx, 1));
      if (width >= 720) {
        final home = tester.getRect(find.bySemanticsLabel('Home'));
        expect(home.top, lessThan(40), reason: 'rail starts at the top');
      }
    });
  }
}
