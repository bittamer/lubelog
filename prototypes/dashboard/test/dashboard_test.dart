import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix_dashboard_prototype/state.dart';
import 'package:odometrix_dashboard_prototype/tokens.dart';

import 'support.dart';

void main() {
  setUpAll(loadFonts);

  Signal signal(WidgetTester t) => t.widget<SignalTheme>(find.byType(SignalTheme)).signal;

  testWidgets('overview applies the approved label and overdue corrections', (tester) async {
    await open(tester);
    expect(find.text('Recorded spending, 1–28 Dec'), findsOneWidget);
    expect(find.text('Recorded cost/km'), findsOneWidget);
    expect(find.text('+32% vs 1–28 Nov'), findsOneWidget);
    // The gauge total appears once, not again above the chart.
    expect(find.text('Rp 3.064.000'), findsOneWidget);
    // Overdue work sits above the gauge and opens Care.
    final overdue = find.text('6 days overdue');
    expect(tester.getTopLeft(overdue).dy, lessThan(tester.getTopLeft(find.text('Rp 3.064.000')).dy));
    await tester.tap(overdue);
    await tester.pumpAndSettle();
    expect(find.text('Care isn’t in this prototype'), findsOneWidget);
  });

  testWidgets('selecting a month updates the headline and legend', (tester) async {
    await open(tester, size: const Size(402, 1700));
    await tester.tap(find.bySemanticsLabel('Oct, Rp 3.410.000'));
    await tester.pumpAndSettle();
    expect(find.text('Rp 3.410.000'), findsOneWidget);
    expect(find.text('+116% vs Sep'), findsOneWidget);
    expect(find.text('Rp 2.560.000'), findsOneWidget);
  });

  testWidgets('selector switches vehicle and Back returns to the overview', (tester) async {
    final state = await open(tester);
    await tester.tap(find.text('All vehicles'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yamaha XSR 155'));
    await tester.pumpAndSettle();
    expect(state.vehicle, 1);
    expect(find.text('Recorded spending'), findsOneWidget);
    expect(find.text('258 km'), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state.vehicle, isNull);
  });

  testWidgets('Back and Escape close a sheet before leaving the page', (tester) async {
    final state = await open(tester, options: {'vehicle': 'xsr'});
    for (final close in [() => tester.binding.handlePopRoute(), () => tester.sendKeyEvent(LogicalKeyboardKey.escape)]) {
      await tester.tap(find.bySemanticsLabel('Add'));
      await tester.pumpAndSettle();
      expect(find.text('Odometer reading'), findsOneWidget);
      await close();
      await tester.pumpAndSettle();
      expect(find.text('Odometer reading'), findsNothing);
      expect(state.vehicle, 1);
    }
  });

  testWidgets('sparse history shows the next service without fuel or zero values', (tester) async {
    await open(tester, options: {'data': 'sparse'}, size: const Size(402, 1200));
    expect(find.text('82 days'), findsOneWidget);
    expect(find.text('Rp 1.970.000'), findsOneWidget);
    for (final absent in ['Fuel efficiency', 'Monthly spending', 'Recorded cost/km', 'Rp 0', '0 km']) {
      expect(find.text(absent), findsNothing, reason: absent);
    }
  });

  testWidgets('a failed load shows no totals and can be retried', (tester) async {
    await open(tester, options: {'data': 'failed'});
    expect(find.textContaining('Rp '), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Rp 3.064.000'), findsOneWidget);
  });

  testWidgets('system theme follows the device and an explicit choice wins', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    final state = await open(tester);
    expect(signal(tester).dark, isTrue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(signal(tester).dark, isFalse);
    state.setMode(Mode.dark);
    await tester.pumpAndSettle();
    expect(signal(tester).dark, isTrue);
  });

  for (final source in ['device', 'app']) {
    testWidgets('reduced motion from the $source removes transitions', (tester) async {
      final state = await open(tester, options: {'theme': 'dark', 'motion': source == 'app' ? 'reduced' : 'system'});
      if (source == 'device') {
        tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
        await tester.pumpAndSettle();
      }
      state.setVehicle(1);
      await tester.pump();
      await tester.pump();
      expect(find.text('Rp 3.064.000'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Prototype settings'));
      await tester.pump();
      await tester.pump();
      final sheet = tester.getRect(find.text('Theme'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getRect(find.text('Theme')), sheet);
    });
  }

  testWidgets('transitions run when motion is allowed', (tester) async {
    final state = await open(tester);
    state.setVehicle(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Rp 3.064.000'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Rp 3.064.000'), findsNothing);
  });

  testWidgets('keyboard reaches and activates the selector', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Rumah Dago garage'), findsOneWidget);
  });
}
