import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/design/page_body.dart';
import 'package:odometrix/app/design/silhouette.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/features/auth/presentation/auth_controller.dart';
import 'package:odometrix/features/vehicles/domain/vehicle_choice.dart';
import 'package:odometrix/features/vehicles/presentation/delete_vehicle_sheet.dart';
import 'package:odometrix/features/vehicles/presentation/vehicle_art.dart';

import 'support.dart';

final sheet = find.byType(BottomSheet);
Finder button(String label) => find.widgetWithText(TextButton, label);
Finder inSheet(String text) => find.descendant(of: sheet, matching: find.text(text));
Finder field(String label) => find.descendant(
  of: find.byWidgetPredicate((widget) => widget is LabelledField && widget.label == label, description: label),
  matching: find.byType(TextField),
);
Finder drawn(Silhouette silhouette) =>
    find.byWidgetPredicate((widget) => widget is SilhouetteArt && widget.silhouette == silhouette);

Future<void> go(WidgetTester tester, String label) => tapVisible(tester, button(label).last);
Future<void> type(WidgetTester tester, String label, String value) async {
  await tester.ensureVisible(field(label));
  await tester.enterText(field(label), value);
  await tester.pump();
}

Future<void> openSelector(WidgetTester tester, String current) => go(tester, current);

const tall = Size(412, 2400);

void main() {
  group('launch', () {
    testWidgets('no vehicles offers to add the first', (tester) async {
      await launch(tester, FakeServer(signedIn: true));
      expect(find.text('No vehicles yet'), findsOneWidget);
      await tester.tap(button('Add vehicle'));
      await settle(tester);
      expect(find.text('New vehicle'), findsOneWidget);
    });

    testWidgets('a single active vehicle opens directly, whatever is archived', (tester) async {
      await launch(tester, FakeServer(signedIn: true, vehicles: [xsr, vario]));
      expect(find.text('XSR 155'), findsNWidgets(2), reason: 'header and dashboard');
      expect(find.text('All vehicles'), findsNothing);
      expect(find.text('No odometer reading yet'), findsOneWidget);
      expect(drawn(Silhouette.motorcycle), findsOneWidget);
      await openSelector(tester, 'XSR 155');
      expect(inSheet('XSR 155'), findsOneWidget);
      expect(inSheet('All vehicles'), findsNothing);
      expect(inSheet('Vario 125'), findsNothing);
      expect(inSheet('1 active, 1 archived'), findsOneWidget);
    });

    testWidgets('several active vehicles open All vehicles, even after one was used', (tester) async {
      await launch(tester, FakeServer(signedIn: true, vehicles: [avanza, xsr, vario]), saved: {'vehicle': 'x'});
      expect(find.text('All vehicles'), findsNWidgets(2), reason: 'header and title');
      expect(find.text('2 active'), findsOneWidget);
      expect(find.text('2 active, 1 archived'), findsOneWidget);
      expect(find.text('Vario 125'), findsNothing);
      await tapVisible(tester, find.text('XSR 155'));
      expect(find.text('No odometer reading yet'), findsOneWidget);
    });

    testWidgets('only archived vehicles is not the same as none', (tester) async {
      await launch(tester, FakeServer(signedIn: true, vehicles: [vario]));
      expect(find.text('No active vehicles'), findsOneWidget);
      expect(find.text('No vehicles yet'), findsNothing);
      await tapVisible(tester, button('Manage vehicles'));
      expect(find.text('Vario 125'), findsOneWidget);
    });

    testWidgets('vehicles that have not arrived are never reported as none', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza]);
      server.refusals['GET vehicle'] = (
        500,
        {'code': 'server_error', 'detail': '', 'field_errors': <String, Object?>{}},
      );
      await launch(tester, server);
      expect(find.text('No vehicles yet'), findsNothing);
      expect(find.textContaining('Can’t open your vehicles'), findsOneWidget);

      server.gate = Completer();
      await tester.tap(button('Try again'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Opening your vehicles…'), findsOneWidget);
      expect(find.text('No vehicles yet'), findsNothing);
      server.gate!.complete();
      server.gate = null;
      await settle(tester);
      expect(find.text('Avanza'), findsNWidgets(2));
    });

    testWidgets('another account never sees the previous vehicles', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza]);
      final container = await launch(tester, server);
      server
        ..user = {...server.user, 'id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0003', 'username': 'budi'}
        ..vehicles = [xsr];
      await tester.runAsync(container.read(authControllerProvider.notifier).refresh);
      server.gate = Completer();
      await tester.pump();
      expect(find.text('Avanza'), findsNothing);
      server.gate!.complete();
      server.gate = null;
      await settle(tester);
      expect(find.text('XSR 155'), findsNWidgets(2));
    });

    testWidgets('returning to the app picks up changes from another device', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza]);
      await launch(tester, server);
      server.vehicles = [avanza, xsr];
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await settle(tester);
      expect(find.text('2 active'), findsWidgets);
      expect(find.text('XSR 155'), findsOneWidget);
    });
  });

  group('switching', () {
    const pages = {
      'Home': ('/', 'Your garage'),
      'History': ('/history', 'Nothing logged yet'),
      'Care': ('/care', 'Nothing scheduled'),
      'Stats': ('/stats', 'Nothing to chart yet'),
    };
    for (final MapEntry(key: label, value: (path, _)) in pages.entries) {
      testWidgets('keeps $label', (tester) async {
        final browser = FakeBrowser(tester);
        await launch(tester, FakeServer(signedIn: true, vehicles: [avanza, xsr]));
        await go(tester, label);
        for (final (from, to) in [('All vehicles', 'Avanza'), ('Avanza', 'XSR 155'), ('XSR 155', 'All vehicles')]) {
          await tapVisible(tester, button(from).first);
          await tester.tap(inSheet(to));
          await settle(tester);
          expect(sheet, findsNothing);
          expect(browser.address, path);
          expect(button(to), findsWidgets);
        }
        if (label != 'Home') expect(find.text(pages[label]!.$2), findsOneWidget);
      });
    }

    testWidgets('the selector marks the choice and shows a picture for each', (tester) async {
      final semantics = tester.ensureSemantics();
      await launch(tester, FakeServer(signedIn: true, vehicles: [avanza, xsr, ioniq]), at: '/care/choose-vehicle');
      Finder row(String name) => find.descendant(of: sheet, matching: button(name));
      expect(tester.getSemantics(row('All vehicles')).flagsCollection.isSelected, Tristate.isTrue);
      expect(tester.getSemantics(row('Avanza')).flagsCollection.isSelected, Tristate.isFalse);
      expect(inSheet('Motorcycle, Combustion'), findsOneWidget);
      expect(inSheet('Car, Battery electric'), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byType(VehicleThumbnail)), findsNWidgets(3));
      semantics.dispose();
    });

    testWidgets('choosing from a vehicle page returns to the last destination', (tester) async {
      final browser = FakeBrowser(tester);
      await launch(tester, FakeServer(signedIn: true, vehicles: [avanza, xsr]));
      await go(tester, 'Stats');
      await go(tester, 'All vehicles');
      await tester.tap(inSheet('Manage vehicles'));
      await settle(tester);
      expect(browser.address, '/vehicles');
      await tester.tap(button('All vehicles').first);
      await settle(tester);
      await tester.tap(inSheet('XSR 155'));
      await settle(tester);
      expect(browser.address, '/stats');
      expect(find.text('XSR 155'), findsOneWidget);
    });

    testWidgets('Back from a form opened in the selector skips the closed sheet', (tester) async {
      final browser = FakeBrowser(tester);
      await launch(tester, FakeServer(signedIn: true, vehicles: [avanza, xsr]));
      await go(tester, 'History');
      await go(tester, 'All vehicles');
      await tester.tap(find.descendant(of: sheet, matching: button('Add vehicle')));
      await settle(tester);
      expect(browser.address, '/vehicles/new');
      await browser.back();
      expect(browser.address, '/history');
      expect(sheet, findsNothing);
      expect(find.text('New vehicle'), findsNothing);
    });
  });

  group('Add', () {
    for (final (name, entry, fuel, charging) in [
      ('combustion', avanza, true, false),
      ('hybrid', vehicle('h', 'Zenix', powertrain: 'hybrid'), true, false),
      ('plug-in hybrid', outlander, true, true),
      ('battery electric', ioniq, false, true),
    ]) {
      testWidgets('offers the energy a $name vehicle uses', (tester) async {
        await launch(tester, FakeServer(signedIn: true, vehicles: [entry]), at: '/add');
        expect(find.text('Fuel'), fuel ? findsOneWidget : findsNothing);
        expect(find.text('Charging'), charging ? findsOneWidget : findsNothing);
        for (final kind in ['Maintenance', 'Expense', 'Odometer', 'Note']) {
          expect(find.text(kind), findsOneWidget);
        }
        expect(find.descendant(of: sheet, matching: iconOf(SignalIcons.down)), findsNothing);
      });
    }

    testWidgets('from All vehicles starts with the last used one and can change it', (tester) async {
      final container = await launch(
        tester,
        FakeServer(signedIn: true, vehicles: [avanza, ioniq, xsr, vario]),
        at: '/history/add',
        saved: {'vehicle': 'i'},
      );
      expect(inSheet('Ioniq 5'), findsOneWidget);
      expect(find.text('Fuel'), findsNothing);
      expect(find.text('Charging'), findsOneWidget);
      await tester.tap(find.text('Charging'));
      await tester.pump();

      await tester.tap(inSheet('Ioniq 5'));
      await settle(tester);
      expect(inSheet('Vario 125'), findsNothing, reason: 'archived');
      await tester.tap(inSheet('XSR 155'));
      await settle(tester);
      expect(find.text('Fuel'), findsOneWidget);
      expect(find.text('Charging'), findsNothing);
      expect(find.textContaining('can’t be logged yet'), findsNothing, reason: 'that was about the other vehicle');
      expect(page.savedPreferences['vehicle'], 'x');
      expect(container.read(chosenVehicleProvider), isNull, reason: 'the page keeps showing all vehicles');
    });

    testWidgets('falls back when the last used vehicle was archived', (tester) async {
      await launch(
        tester,
        FakeServer(signedIn: true, vehicles: [avanza, xsr, vario]),
        at: '/add',
        saved: {'vehicle': 'v'},
      );
      expect(inSheet('Avanza'), findsOneWidget);
      expect(inSheet('Vario 125'), findsNothing);
    });
  });

  group('the form', () {
    testWidgets('three answers add a vehicle and open its dashboard', (tester) async {
      final browser = FakeBrowser(tester);
      final server = FakeServer(signedIn: true);
      await launch(tester, server);
      await tapVisible(tester, button('Add vehicle'));
      await type(tester, 'Name', ' XSR 155 ');
      await tapVisible(tester, button('Motorcycle'));
      await tapVisible(tester, button('Combustion'));
      await go(tester, 'Save vehicle');
      expect(server.bodies['create'], {'name': 'XSR 155', 'vehicle_class': 'motorcycle', 'powertrain': 'combustion'});
      expect(browser.address, '/');
      expect(find.text('XSR 155'), findsNWidgets(2));
      expect(find.text('No odometer reading yet'), findsOneWidget);
      await browser.forward();
      expect(find.widgetWithText(TextField, 'XSR 155'), findsNothing, reason: 'the next form starts empty');
    });

    testWidgets('a second vehicle opens too, and unlocks All vehicles', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza]);
      final container = await launch(tester, server);
      await go(tester, 'Care');
      await openSelector(tester, 'Avanza');
      await tester.tap(find.descendant(of: sheet, matching: button('Add vehicle')));
      await settle(tester);
      await type(tester, 'Name', 'Ioniq 5');
      await tapVisible(tester, button('Car'));
      await tapVisible(tester, button('Battery electric'));
      await go(tester, 'Save vehicle');
      expect(container.read(chosenVehicleProvider)!.name, 'Ioniq 5');
      await openSelector(tester, 'Ioniq 5');
      expect(inSheet('All vehicles'), findsOneWidget);
    });

    testWidgets('says what is missing and sends nothing', (tester) async {
      final server = FakeServer(signedIn: true);
      await launch(tester, server, at: '/vehicles/new');
      await go(tester, 'Save vehicle');
      for (final message in ['Enter a name.', 'Choose a class.', 'Choose a powertrain.']) {
        expect(find.text(message), findsOneWidget);
      }
      expect(server.requests.where((request) => request.startsWith('POST')), isEmpty);

      expect(find.text('Some fields need attention.'), findsOneWidget);
      await type(tester, 'Name', 'Avanza');
      expect(find.text('Enter a name.'), findsNothing, reason: 'corrected');
      await tapVisible(tester, button('Car'));
      expect(find.text('Choose a class.'), findsNothing);
      expect(find.text('Choose a powertrain.'), findsOneWidget);
      await tapVisible(tester, button('Hybrid'));
      expect(find.text('Some fields need attention.'), findsNothing);
    });

    testWidgets('checks optional details and opens the section that hides a problem', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza]);
      await launch(tester, server, at: '/vehicles/a/edit', size: tall);
      await tapVisible(tester, button('Ownership'));
      await type(tester, 'Purchase price (IDR)', 'a lot');
      await type(tester, 'Odometer at purchase (km)', '-3');
      await tapVisible(tester, button('Ownership'));
      await type(tester, 'Year', '1802');
      await go(tester, 'Save changes');
      expect(find.text('Enter a number, such as 12.5.'), findsNWidgets(2));
      expect(find.text('Enter a year from 1885 to 2100.'), findsOneWidget);
      expect(server.requests.where((request) => request.startsWith('PATCH')), isEmpty);
    });

    testWidgets('an edit sends only what changed, and clearing sends null', (tester) async {
      final car = vehicle(
        'a',
        'Avanza',
        more: {
          'make': 'Toyota',
          'fuel_tank_litres': '43.00',
          'purchase_price': '251900000.125',
          'purchase_currency': 'IDR',
          'purchase_odometer_km': 12,
          'purchased_at': '2022-03-14',
        },
      );
      final server = FakeServer(signedIn: true, vehicles: [car]);
      final browser = FakeBrowser(tester);
      await launch(tester, server, size: tall);
      await tapVisible(tester, button('Vehicle profile'));
      expect(find.text('Mar 14, 2022'), findsOneWidget);
      expect(find.textContaining('251,900,000'), findsOneWidget);
      await go(tester, 'Edit');
      expect(find.text('251,900,000.125'), findsOneWidget);

      await go(tester, 'Save changes');
      expect(server.requests.where((request) => request.startsWith('PATCH')), isEmpty, reason: 'nothing changed');
      expect(browser.address, '/vehicles/a');

      await go(tester, 'Edit');
      await type(tester, 'Make', '');
      await type(tester, 'Purchase price (IDR)', '250,000,000');
      await type(tester, 'Odometer at purchase (km)', '');
      await tester.tap(iconOf(SignalIcons.close).last);
      await tester.pump();
      await tapVisible(tester, button('Battery electric'));
      expect(field('Fuel tank (L)'), findsNothing);
      await type(tester, 'Battery capacity (kWh)', '72.6');
      await go(tester, 'Save changes');
      expect(server.bodies['edit'], {
        'powertrain': 'battery_electric',
        'make': '',
        'fuel_tank_litres': null,
        'battery_capacity_kwh': '72.6',
        'purchased_at': null,
        'purchase_price': '250000000',
        'purchase_odometer_km': null,
      });
      expect(browser.address, '/vehicles/a');
      expect(find.text('72.6\u00a0kWh'), findsOneWidget);
    });

    testWidgets('miles, gallons and Indonesian numbers are stored in kilometres and litres', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza]);
      await launch(
        tester,
        server,
        at: '/vehicles/a/edit',
        size: tall,
        saved: {'language': 'id', 'distance': 'mi', 'volume': 'gallon'},
      );
      await tapVisible(tester, button('Kepemilikan'));
      await type(tester, 'Tangki BBM (gal)', '13,2');
      await type(tester, 'Odometer saat beli (mi)', '10.000');
      await type(tester, 'Harga beli (IDR)', '251.900.000');
      await go(tester, 'Simpan perubahan');
      expect(server.bodies['edit'], {
        'fuel_tank_litres': '49.97',
        'purchase_price': '251900000',
        'purchase_odometer_km': 16093,
      });
    });

    testWidgets('a date is picked in a calendar, and a sale before the purchase is refused', (tester) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [
          vehicle('a', 'Avanza', more: {'purchased_at': '2022-03-14'}),
        ],
      );
      await launch(tester, server, at: '/vehicles/a/edit', size: tall);
      await tapVisible(tester, find.byType(DateField).last);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.text('Not set'), findsOneWidget);

      await tapVisible(tester, find.byType(DateField).first);
      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await settle(tester);
      expect(find.text('Mar 20, 2022'), findsOneWidget);

      server.vehicles = [
        vehicle('a', 'Avanza', more: {'purchased_at': '2022-03-14', 'sold_at': '2022-03-15'}),
      ];
      await launch(tester, server, at: '/vehicles/a/edit', size: tall);
      await tapVisible(tester, find.byType(DateField).first);
      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await settle(tester);
      await go(tester, 'Save changes');
      expect(find.text('The sale can’t come before the purchase.'), findsOneWidget);
      expect(server.bodies['edit'], isNull);
    });

    testWidgets('fields the server refuses are marked', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza]);
      server.refusals['PATCH vehicle'] = (
        400,
        {
          'code': 'invalid',
          'detail': '',
          'field_errors': {
            'vin': ['No.'],
          },
        },
      );
      await launch(tester, server, at: '/vehicles/a/edit', size: tall);
      await type(tester, 'VIN or frame number', 'X');
      await go(tester, 'Save changes');
      expect(find.text('Check this value.'), findsOneWidget);
      expect(find.text('Some fields need attention.'), findsOneWidget);
    });

    testWidgets('Back keeps an unfinished form, and starting over empties it', (tester) async {
      final browser = FakeBrowser(tester);
      await launch(tester, FakeServer(signedIn: true));
      await tapVisible(tester, button('Add vehicle'));
      expect(find.textContaining('unsaved changes'), findsNothing);
      await browser.back();
      await tapVisible(tester, button('Add vehicle'));
      expect(find.textContaining('unsaved changes'), findsNothing, reason: 'nothing was entered');

      await type(tester, 'Name', 'XSR');
      await tapVisible(tester, button('Motorcycle'));
      await browser.back();
      expect(browser.address, '/');
      await tapVisible(tester, button('Add vehicle'));
      expect(find.textContaining('unsaved changes'), findsOneWidget);
      expect(find.text('XSR'), findsOneWidget);
      await tapVisible(tester, button('Start over'));
      expect(find.text('XSR'), findsNothing);
      expect(find.textContaining('unsaved changes'), findsNothing);
    });

    testWidgets('signing out discards an unfinished form', (tester) async {
      final container = await launch(tester, FakeServer(signedIn: true));
      await tapVisible(tester, button('Add vehicle'));
      await type(tester, 'Name', 'Secret');
      await tester.tap(iconButton(SignalIcons.close));
      await settle(tester);
      await openSettings(tester);
      await tapVisible(tester, find.text('Sign out'));
      await enterCredentials(tester);
      await tester.tap(signInButton);
      await settle(tester);
      expect(container.read(chosenVehicleProvider), isNull);
      await tapVisible(tester, button('Add vehicle'));
      expect(find.text('Secret'), findsNothing);
    });

    testWidgets('an unreachable server keeps every entry', (tester) async {
      final server = FakeServer(signedIn: true);
      await launch(tester, server, at: '/vehicles/new');
      await type(tester, 'Name', 'Avanza');
      await tapVisible(tester, button('Car'));
      await tapVisible(tester, button('Combustion'));
      server.reachable = false;
      await go(tester, 'Save vehicle');
      expect(find.textContaining('Can’t confirm the save'), findsOneWidget);
      expect(find.text('Avanza'), findsOneWidget);
      expect(server.vehicles, isEmpty);
      server.reachable = true;
      await go(tester, 'Save vehicle');
      expect(server.vehicles, hasLength(1));
    });

    testWidgets('a lost answer adds one vehicle, with whatever was corrected since', (tester) async {
      final server = FakeServer(signedIn: true);
      await launch(tester, server, at: '/vehicles/new');
      await type(tester, 'Name', 'Avansa');
      await tapVisible(tester, button('Car'));
      await tapVisible(tester, button('Combustion'));
      server.lostAnswers.add('POST vehicle');
      await go(tester, 'Save vehicle');
      expect(find.textContaining('Can’t confirm the save'), findsOneWidget);
      expect(server.vehicles, hasLength(1));

      await type(tester, 'Name', 'Avanza');
      await go(tester, 'Save vehicle');
      expect(server.vehicles.map((entry) => entry['name']), ['Avanza']);
      expect(find.text('Avanza'), findsNWidgets(2));
    });

    testWidgets('an unknown vehicle says so', (tester) async {
      for (final at in ['/vehicles/gone', '/vehicles/gone/edit']) {
        await launch(tester, FakeServer(signedIn: true, vehicles: [avanza]), at: at);
        expect(find.text('This vehicle isn’t in your garage.'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('photos', () {
    testWidgets('a photo replaces the silhouette and can be removed', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [xsr]);
      await launch(tester, server, at: '/vehicles/x/edit', size: tall);
      await tapVisible(tester, button('Photo'));
      await tapVisible(tester, button('Add photo'));
      expect(find.byType(Image), findsNothing, reason: 'cancelled');
      page.nextPhoto = smallPhoto;
      await tapVisible(tester, button('Add photo'));
      expect(find.byType(Image), findsOneWidget);
      // Another tab signed in meanwhile, so the first upload is refused and sent again.
      server.replaceToken();
      await go(tester, 'Save changes');
      expect(server.requests.where((request) => request.startsWith('PUT')), hasLength(2));
      expect(server.photos, hasLength(1));
      expect(find.byType(Image), findsWidgets);
      await showPhotos(tester);
      expect(drawn(Silhouette.motorcycle), findsNothing);

      await go(tester, 'Edit');
      await tapVisible(tester, button('Remove photo'));
      expect(server.photos, hasLength(1), reason: 'not before saving');
      await go(tester, 'Save changes');
      expect(server.photos, isEmpty);
      expect(drawn(Silhouette.motorcycle), findsWidgets);
    });

    testWidgets('a photo that cannot be loaded or decoded leaves the silhouette', (tester) async {
      final broken = vehicle('a', 'Avanza', more: {'photo_version': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0009'});
      final server = FakeServer(signedIn: true, vehicles: [broken]);
      await launch(tester, server);
      expect(server.requests.where((request) => request.endsWith('/photo/')), hasLength(1));
      expect(drawn(Silhouette.car), findsOneWidget);

      server.photos['a'] = smallPhoto.sublist(0, 20);
      await launch(tester, server);
      await settle(tester);
      expect(drawn(Silhouette.car), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a refused photo keeps the saved vehicle and never adds a second', (tester) async {
      final server = FakeServer(signedIn: true);
      server.refusals['PUT photo'] = (
        400,
        {'code': 'invalid_photo', 'detail': '', 'field_errors': <String, Object?>{}},
      );
      await launch(tester, server, at: '/vehicles/new', size: tall);
      await type(tester, 'Name', 'Avanza');
      await tapVisible(tester, button('Car'));
      await tapVisible(tester, button('Combustion'));
      await tapVisible(tester, button('Photo'));
      page.nextPhoto = smallPhoto;
      await tapVisible(tester, button('Add photo'));
      await go(tester, 'Save vehicle');
      expect(find.text('The vehicle is saved, but its photo isn’t.'), findsOneWidget);
      expect(find.textContaining('That file can’t be used'), findsOneWidget);
      expect(server.vehicles, hasLength(1));

      await go(tester, 'Save vehicle');
      expect(server.vehicles, hasLength(1));
      expect(server.photos, hasLength(1));
      expect(server.requests.where((request) => request.startsWith('POST')), hasLength(1));
    });

    testWidgets('a photo over the installation’s limit is refused before it is sent', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza])..installation['attachment_max_mb'] = 2;
      await launch(tester, server, at: '/vehicles/a/edit', size: tall);
      await tapVisible(tester, button('Photo'));
      page.nextPhoto = Uint8List(2 * 1024 * 1024 + 1);
      await tapVisible(tester, button('Add photo'));
      expect(find.textContaining('too large. Choose one up to 2 MB'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });
  });

  group('the profile', () {
    testWidgets('archiving keeps the vehicle out of active use, and restoring brings it back', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza, xsr]);
      final container = await launch(tester, server, size: tall);
      await tapVisible(tester, find.text('XSR 155'));
      await tapVisible(tester, button('Vehicle profile'));
      await go(tester, 'Archive vehicle');
      expect(find.textContaining('Archived on Dec 29, 2026'), findsOneWidget);
      expect(server.vehicles, hasLength(2));
      // One active vehicle is left, so that one is open now.
      expect(container.read(chosenVehicleProvider)!.name, 'Avanza');
      await go(tester, 'Add');
      expect(inSheet('XSR 155'), findsNothing);
      await tester.tap(iconButton(SignalIcons.close));
      await settle(tester);

      await go(tester, 'Vehicles');
      expect(find.text('Archived'), findsOneWidget);
      await tapVisible(tester, find.text('XSR 155'));
      await go(tester, 'Restore vehicle');
      expect(find.textContaining('Archived on'), findsNothing);
      await go(tester, 'Home');
      expect(find.text('2 active'), findsNothing, reason: 'the choice from before still counts');
      expect(container.read(chosenVehicleProvider)!.name, 'XSR 155');
    });

    testWidgets('a failed archive changes nothing and says so', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza]);
      await launch(tester, server, at: '/vehicles/a', size: tall);
      server.reachable = false;
      await go(tester, 'Archive vehicle');
      expect(find.textContaining('so nothing changed'), findsOneWidget);
      expect(find.textContaining('Archived on'), findsNothing);
    });

    group('permanent deletion', () {
      Finder deletion() => find.byType(DeleteVehicleSheet);

      for (final (name, id) in [('Avanza', 'a'), ('Vario 125', 'v')]) {
        testWidgets('names $name, asks once and keeps the other vehicle', (tester) async {
          final server = FakeServer(signedIn: true, vehicles: [avanza, vario]);
          final browser = FakeBrowser(tester);
          await launch(tester, server, at: '/vehicles/$id', size: tall);
          await go(tester, 'Delete permanently');
          expect(find.text('Delete $name?'), findsOneWidget);
          expect(server.requests.where((request) => request.startsWith('DELETE')), isEmpty);
          await go(tester, 'Delete $name permanently');
          expect(server.vehicles.map((vehicle) => vehicle['id']), [id == 'a' ? 'v' : 'a']);
          expect(browser.address, '/vehicles');
          expect(find.byType(VehicleRow), findsOneWidget);
          expect(find.text(name), findsNothing);
        });
      }

      testWidgets('keeping the vehicle or going Back sends nothing', (tester) async {
        final server = FakeServer(signedIn: true, vehicles: [avanza, vario]);
        final browser = FakeBrowser(tester);
        await launch(tester, server, at: '/vehicles/a', size: tall);
        for (final leave in [() => go(tester, 'Keep Avanza'), browser.back]) {
          await go(tester, 'Delete permanently');
          expect(browser.address, '/vehicles/a/delete');
          await leave();
          await settle(tester);
          expect(deletion(), findsNothing);
          expect(browser.address, '/vehicles/a');
        }
        expect(server.vehicles, hasLength(2));
        expect(server.requests.where((request) => request.startsWith('DELETE')), isEmpty);
      });

      testWidgets('asks for the password when proof is old, and cancelling keeps the vehicle', (tester) async {
        final server = FakeServer(signedIn: true, vehicles: [avanza, vario])..proven = false;
        await launch(tester, server, at: '/vehicles/a', size: tall);
        await go(tester, 'Delete permanently');
        await go(tester, 'Delete Avanza permanently');
        expect(find.byType(TextField), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'wrong');
        await go(tester, 'Delete Avanza permanently');
        expect(find.textContaining('That password isn’t right'), findsOneWidget);
        await go(tester, 'Keep Avanza');
        expect(deletion(), findsNothing);
        expect(server.vehicles, hasLength(2));

        await go(tester, 'Delete permanently');
        await go(tester, 'Delete Avanza permanently');
        await tester.enterText(find.byType(TextField), password);
        await go(tester, 'Delete Avanza permanently');
        expect(deletion(), findsNothing);
        expect(server.vehicles.map((vehicle) => vehicle['id']), ['v']);
      });

      testWidgets('returns from the provider to the same question, not to a deletion', (tester) async {
        final server = FakeServer(signedIn: true, mode: 'oidc', method: 'oidc', vehicles: [avanza, vario])
          ..proven = false;
        await launch(tester, server, at: '/vehicles/a', size: tall);
        await go(tester, 'Delete permanently');
        await go(tester, 'Delete Avanza permanently');
        await go(tester, 'Confirm with Pocket ID');
        expect(server.returnTo, '/vehicles/a/delete');
        expect(page.visitedPages, hasLength(1));
        await tester.pumpWidget(const SizedBox());

        for (final (outcome, text) in [
          ('different_account', 'different Pocket ID account'),
          ('confirmed', 'You’re confirmed'),
        ]) {
          server.proven = outcome == 'confirmed';
          await launch(tester, server, at: '/vehicles/a/delete?identity=$outcome', size: tall);
          expect(find.textContaining(text), findsOneWidget);
          expect(server.vehicles, hasLength(2));
          if (!server.proven) await tester.pumpWidget(const SizedBox());
        }
        await go(tester, 'Delete Avanza permanently');
        expect(server.vehicles, hasLength(1));
      });

      testWidgets('a lost answer is not reported as either, and trying again settles it', (tester) async {
        final server = FakeServer(signedIn: true, vehicles: [avanza, vario]);
        await launch(tester, server, at: '/vehicles/a', size: tall);
        await go(tester, 'Delete permanently');
        server.lostAnswers.add('DELETE vehicle');
        await go(tester, 'Delete Avanza permanently');
        expect(find.textContaining('Can’t confirm that Avanza is deleted'), findsOneWidget);
        await go(tester, 'Delete Avanza permanently');
        expect(deletion(), findsNothing);
        expect(find.byType(VehicleRow), findsOneWidget);
      });
    });

    testWidgets('the way up leads to every vehicle', (tester) async {
      await launch(tester, FakeServer(signedIn: true, vehicles: [avanza, vario]), at: '/vehicles/a');
      await tapVisible(tester, find.descendant(of: find.byType(BackLink), matching: button('Vehicles')));
      expect(find.byType(VehicleRow), findsNWidgets(2));
    });
  });
}

Finder iconOf(SignalIcons icon) =>
    find.byWidgetPredicate((widget) => widget is SignalIcon && widget.icon == icon, description: '$icon');
