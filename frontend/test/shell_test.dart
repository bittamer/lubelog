import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/design/signal.dart';
import 'package:odometrix/app/destination.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/app/preferences.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/features/auth/presentation/sign_in_screen.dart';
import 'package:odometrix/features/vehicles/domain/vehicle_choice.dart';
import 'package:odometrix/features/settings/domain/about.dart';

import 'support.dart';

const phone = Size(393, 852);
const desktop = Size(1180, 800);

/// What each destination says while it is empty, to tell the pages apart.
const pages = {
  'Home': 'No vehicles yet',
  'History': 'Nothing logged yet',
  'Care': 'Nothing scheduled',
  'Stats': 'Nothing to chart yet',
};

Finder destination(String label) => find.widgetWithText(TextButton, label);
final sheet = find.byType(BottomSheet);

Future<void> go(WidgetTester tester, String label) => tapVisible(tester, destination(label).last);

void main() {
  testWidgets('phones get a bottom bar and wider windows a rail, at 720 px', (tester) async {
    for (final (width, rail) in [(393.0, false), (719.0, false), (720.0, true), (1180.0, true)]) {
      await launch(tester, FakeServer(signedIn: true), size: Size(width, 800));
      final spots = [for (final label in pages.keys) tester.getCenter(destination(label))];
      final add = tester.getCenter(destination('Add'));
      if (rail) {
        expect(spots.map((spot) => spot.dx).toSet(), hasLength(1), reason: '$width');
        expect(spots.first.dx, lessThan(92));
        expect(add.dy, lessThan(spots.first.dy));
      } else {
        expect(spots.map((spot) => spot.dy).toSet(), hasLength(1), reason: '$width');
        expect(spots.first.dy, greaterThan(700));
        expect(add.dx, moreOrLessEquals(width / 2, epsilon: 1));
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('turning a phone keeps the page and the open sheet', (tester) async {
    await launch(tester, FakeServer(signedIn: true), size: phone);
    await go(tester, 'Care');
    await go(tester, 'Add');
    tester.view.physicalSize = const Size(852, 393);
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(find.text('Nothing scheduled'), findsOneWidget);
  });

  for (final (name, size) in [('phone', phone), ('desktop', desktop)]) {
    testWidgets('$name: every destination opens, marks itself and offers Add', (tester) async {
      final semantics = tester.ensureSemantics();
      final browser = FakeBrowser(tester);
      await launch(tester, FakeServer(signedIn: true), size: size);
      for (final MapEntry(key: label, value: text) in pages.entries) {
        await go(tester, label);
        expect(find.text(text), findsOneWidget);
        for (final other in pages.keys) {
          expect(
            tester.getSemantics(destination(other)).flagsCollection.isSelected,
            other == label ? Tristate.isTrue : Tristate.isFalse,
            reason: '$other on $label',
          );
        }
        final address = browser.address;
        await go(tester, 'Add');
        expect(sheet, findsOneWidget);
        expect(find.text('Add a record'), findsOneWidget);
        expect(browser.address, endsWith('/add'));
        await browser.back();
        expect(sheet, findsNothing);
        expect(browser.address, address);
        expect(find.text(text), findsOneWidget);
      }
      semantics.dispose();
    });
  }

  testWidgets('Back walks through destinations and then leaves the app', (tester) async {
    final browser = FakeBrowser(tester);
    await launch(tester, FakeServer(signedIn: true));
    await go(tester, 'History');
    await go(tester, 'Stats');
    await openSettings(tester);
    for (final expected in ['/stats', '/history', '/']) {
      await browser.back();
      expect(browser.address, expected);
    }
    expect(find.text('No vehicles yet'), findsOneWidget);
    await browser.forward();
    expect(find.text('Nothing logged yet'), findsOneWidget);
    await browser.back();
    await browser.back();
    expect(browser.left, isTrue);
  });

  final waysOut = <String, Future<void> Function(WidgetTester)>{
    'the close button': (tester) => tester.tap(iconButton(SignalIcons.close)),
    'the scrim': (tester) => tester.tapAt(const Offset(200, 20)),
    'Escape': (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
    'a downward drag': (tester) => tester.fling(find.text('Add a record'), const Offset(0, 500), 2000),
  };
  for (final MapEntry(key: way, value: leave) in waysOut.entries) {
    testWidgets('$way closes a sheet once and Back does not reopen it', (tester) async {
      final browser = FakeBrowser(tester);
      await launch(tester, FakeServer(signedIn: true), size: phone);
      await go(tester, 'History');
      await go(tester, 'Add');
      await leave(tester);
      await settle(tester);
      expect(sheet, findsNothing);
      expect(browser.address, '/history');
      expect(find.text('Nothing logged yet'), findsOneWidget);
      await browser.back();
      expect(browser.address, '/');
      expect(sheet, findsNothing);
    });
  }

  testWidgets('two quick taps on Close leave the page underneath alone', (tester) async {
    final browser = FakeBrowser(tester);
    await launch(tester, FakeServer(signedIn: true));
    await go(tester, 'History');
    await go(tester, 'Add');
    await tester.tap(iconButton(SignalIcons.close));
    await tester.tap(iconButton(SignalIcons.close), warnIfMissed: false);
    await settle(tester);
    expect(browser.address, '/history');
  });

  testWidgets('a sheet opened from a link closes onto its page instead of leaving', (tester) async {
    final browser = FakeBrowser(tester);
    await launch(tester, FakeServer(signedIn: true), at: '/care/add');
    expect(sheet, findsOneWidget);
    await tester.tap(iconButton(SignalIcons.close));
    await settle(tester);
    expect(sheet, findsNothing);
    expect(find.text('Nothing scheduled'), findsOneWidget);
    expect((browser.address, browser.left), ('/care', false));
  });

  testWidgets('choosing what to add says it cannot be logged yet', (tester) async {
    final semantics = tester.ensureSemantics();
    await launch(tester, FakeServer(signedIn: true, vehicles: [outlander]));
    await go(tester, 'Add');
    for (final kind in ['Fuel', 'Charging', 'Maintenance', 'Expense', 'Odometer', 'Note']) {
      await tapVisible(tester, destination(kind));
      final message = find.textContaining('$kind can’t be logged yet');
      expect(message, findsOneWidget);
      expect(tester.getSemantics(message).flagsCollection.isLiveRegion, isTrue);
    }
    semantics.dispose();
  });

  testWidgets('the selector and Add are honest about an empty garage', (tester) async {
    await launch(tester, FakeServer(signedIn: true));
    await go(tester, 'All vehicles');
    expect(find.text('Choose a vehicle'), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('No vehicles yet')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Add vehicle')), findsOneWidget);
    expect(find.text('Manage vehicles'), findsNothing);
    await tester.tap(iconButton(SignalIcons.close));
    await settle(tester);
    await go(tester, 'Add');
    expect(find.textContaining('Every record belongs to a vehicle'), findsOneWidget);
    expect(find.text('Fuel'), findsNothing);
  });

  testWidgets('a chosen vehicle stays chosen while the destination, language, units and theme change', (tester) async {
    final container = await launch(tester, FakeServer(signedIn: true, vehicles: [avanza, xsr]));
    await go(tester, 'History');
    await go(tester, 'All vehicles');
    await tapVisible(tester, find.text('XSR 155'));
    expect(sheet, findsNothing);
    expect(find.text('Nothing logged yet'), findsOneWidget, reason: 'the destination stays');
    expect(find.text('XSR 155'), findsOneWidget);

    await go(tester, 'Stats');
    await openSettings(tester);
    await tapVisible(tester, find.text('Light'));
    await tapVisible(tester, find.text('mi'));
    await tapVisible(tester, find.text('gal (US)'));
    await tapVisible(tester, find.text('Bahasa Indonesia'));
    expect(find.text('Pengaturan'), findsOneWidget);
    expect(find.text('XSR 155'), findsOneWidget);
    expect(container.read(destinationProvider), Destination.stats);
    expect(container.read(unitsProvider), const Units(distance: DistanceUnit.mi, volume: VolumeUnit.gallon));

    await openSettings(tester);
    expect(find.text('Belum ada grafik'), findsOneWidget, reason: 'the Settings button returns to Stats');
    expect(find.text('XSR 155'), findsOneWidget);
    expect(Theme.of(tester.element(find.byType(Scaffold))).brightness, Brightness.light);
  });

  testWidgets('a vehicle that has left the garage falls back to All vehicles', (tester) async {
    final container = await launch(tester, FakeServer(signedIn: true, vehicles: [avanza, xsr]));
    container.read(vehicleChoiceProvider.notifier).choose('gone');
    await tester.pumpAndSettle();
    expect(container.read(chosenVehicleProvider), isNull);
    expect(find.text('All vehicles'), findsWidgets);
  });

  testWidgets('signing out forgets the chosen vehicle, and Back neither reveals nor traps', (tester) async {
    final browser = FakeBrowser(tester);
    final container = await launch(tester, FakeServer(signedIn: true, vehicles: [avanza, xsr]));
    container.read(vehicleChoiceProvider.notifier).choose('a');
    await go(tester, 'History');
    await openSettings(tester);
    await tapVisible(tester, find.text('Sign out'));
    expect(container.read(chosenVehicleProvider), isNull);
    for (var presses = 0; !browser.left; presses++) {
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(browser.address, '/sign-in');
      expect(presses, lessThan(3), reason: 'Back is trapped');
      await browser.back();
    }
  });

  testWidgets('signing in again never leaves an entry that bounces', (tester) async {
    final browser = FakeBrowser(tester);
    await launch(tester, FakeServer(signedIn: true));
    await openSettings(tester);
    await tapVisible(tester, find.text('Sign out'));
    await browser.back();
    await enterCredentials(tester);
    await tester.tap(signInButton);
    await settle(tester);
    await browser.forward();
    expect(find.text('No vehicles yet'), findsOneWidget);
    await browser.back();
    await browser.back();
    expect(browser.left, isTrue);
  });

  testWidgets('an unknown address opens Home', (tester) async {
    final browser = FakeBrowser(tester);
    await launch(tester, FakeServer(signedIn: true), at: '/fleet/invoices');
    expect(find.text('No vehicles yet'), findsOneWidget);
    expect((browser.address, browser.length), ('/', 1));
  });

  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('${theme.name}: About credits LubeLogger and shows its license', (tester) async {
      final browser = FakeBrowser(tester);
      await launch(tester, FakeServer(signedIn: true), theme: theme);
      await openSettings(tester);
      await tapVisible(tester, find.text('About Odometrix'));
      expect(find.textContaining('rewrite of LubeLogger, originally developed by Hargata Softworks'), findsOneWidget);
      for (final paragraph in mitLicense) {
        await tester.ensureVisible(find.text(paragraph));
        final signal = Signal.of(tester.element(find.text(paragraph)));
        expect(tester.widget<Text>(find.text(paragraph)).style!.color, signal.ink);
      }
      await tapVisible(tester, find.text('LubeLogger on GitHub'));
      expect(page.openedLinks, ['https://github.com/hargata/lubelog']);
      await browser.back();
      expect(browser.address, '/settings');
    });
  }

  testWidgets('sheets slide in, and appear at once with reduced motion', (tester) async {
    for (final reduced in [false, true]) {
      await launch(tester, FakeServer(signedIn: true), reducedMotion: reduced);
      final resting = tester.view.physicalSize.height;
      await tester.tap(destination('Add'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      final early = tester.getTopLeft(find.text('Add a record')).dy;
      await tester.pumpAndSettle();
      final late = tester.getTopLeft(find.text('Add a record')).dy;
      expect(late, lessThan(resting));
      expect(early, reduced ? late : greaterThan(late));
      await tester.pumpWidget(const SizedBox());
    }
  });
}
