import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/design/fact_panel.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/core/storage/attachment_store.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/features/auth/presentation/auth_controller.dart';
import 'package:odometrix/features/dashboard/presentation/home_screen.dart';
import 'package:odometrix/features/vehicles/presentation/vehicle_profile_screen.dart';
import 'package:odometrix/features/vehicles/presentation/vehicles_screen.dart';

import 'support.dart';

void main() {
  testWidgets('an owner finds their garage after signing in and returns to it later', (tester) async {
    final server = FakeServer();
    server.garage = {...server.garage, 'name': 'Garasi Sari', 'currency': 'SGD'};
    await launch(tester, server);
    expect(server.requests, isNot(contains('GET /api/v1/garages/')));

    for (var visit = 0; visit < 2; visit++) {
      await enterCredentials(tester);
      await tester.tap(signInButton);
      await settle(tester);
      expect(find.text('Garasi Sari'), findsOneWidget);
      expect(find.text('SGD'), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      await openSettings(tester);
      await tapVisible(tester, find.text('Sign out'));
    }

    await tester.pumpWidget(const SizedBox());
    await launch(tester, server..signedIn = true); // A reload.
    expect(find.text('Garasi Sari'), findsOneWidget);
  });

  testWidgets('a garage that cannot be opened says so and can be retried', (tester) async {
    final server = FakeServer(signedIn: true)..garageReachable = false;
    await launch(tester, server);
    expect(find.textContaining('Can’t open your vehicles'), findsOneWidget);
    expect(find.text('IDR'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);

    server.garageReachable = true;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('My garage'), findsOneWidget);
    expect(find.textContaining('Can’t open your'), findsNothing);
  });

  testWidgets('another account never sees the previous garage, even while loading', (tester) async {
    final server = FakeServer(signedIn: true);
    final container = await launch(tester, server);
    final height = tester.getSize(find.byType(FactPanel).first).height;
    expect(find.text('My garage'), findsOneWidget);

    // Someone else signed in from another tab.
    server
      ..user = {...server.user, 'id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0003', 'username': 'budi', 'display_name': ''}
      ..garage = {...server.garage, 'name': 'Garasi Budi'};
    await tester.runAsync(container.read(authControllerProvider.notifier).check);
    server.gate = Completer();
    await tester.pump();
    expect(find.text('My garage'), findsNothing);
    expect(find.text('Opening…'), findsOneWidget);
    expect(tester.getSize(find.byType(FactPanel).first).height, height);

    server.gate!.complete();
    server.gate = null;
    await settle(tester);
    expect(find.text('Garasi Budi'), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('owner updates garage name and currency before lock, then only name after lock', (tester) async {
    final storage = FakeStorage();
    final server = FakeServer(signedIn: true, vehicles: [avanza]);
    await launch(tester, server, storage: storage, at: '/settings');

    expect(find.text('My garage · IDR'), findsOneWidget);
    await tapVisible(tester, find.text('Your garage'));

    // Change name and pick SGD via currency chip before any monetary record.
    await tester.enterText(find.byType(TextField).first, 'Rumah Wulandari');
    await tapVisible(tester, find.widgetWithText(TextButton, 'SGD'));
    await tapVisible(tester, find.widgetWithText(ActionButton, 'Save changes'));

    // Returned to Settings with updated subtitle and live spending example in SGD.
    expect(find.text('Rumah Wulandari · SGD'), findsOneWidget);
    expect(find.textContaining('SGD'), findsWidgets);

    // Persists across offline restart.
    final savedPrefs = {...page.savedPreferences};
    await tester.pumpWidget(const SizedBox());
    server.reachable = false;
    await launch(tester, server, storage: storage, at: '/settings', saved: savedPrefs);
    expect(find.text('Rumah Wulandari · SGD'), findsOneWidget);

    // Offline attempt to save reports offline error and keeps input.
    await tapVisible(tester, find.text('Your garage'));
    await tester.enterText(find.byType(TextField).first, 'Offline Name');
    await tapVisible(tester, find.widgetWithText(ActionButton, 'Save changes'));
    expect(find.textContaining('Can’t reach Odometrix'), findsOneWidget);

    // First monetary record locks currency on the server; stale form gets 409 currency_locked and refreshes.
    server
      ..reachable = true
      ..garage = {...server.garage, 'currency_locked': true};
    await tapVisible(tester, find.widgetWithText(TextButton, 'USD'));
    await tapVisible(tester, find.widgetWithText(ActionButton, 'Save changes'));
    expect(find.textContaining('Currency is locked to SGD'), findsWidgets);
    expect(find.text('Locked'), findsOneWidget);

    // Renaming still works once currency is locked.
    await tester.enterText(find.byType(TextField).first, 'Garasi Utama');
    await tapVisible(tester, find.widgetWithText(ActionButton, 'Save changes'));
    expect(find.text('Garasi Utama · SGD · Locked'), findsOneWidget);
    expect(server.garage['currency'], 'SGD');
  });

  testWidgets('non-owner sees read-only garage settings and Settings reaches documents and cache', (tester) async {
    final storage = FakeStorage();
    const account = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001';
    const garageId = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';
    final server = FakeServer(signedIn: true, vehicles: [avanza])
      ..garage['role'] = 'viewer'
      ..attachments = [attachment('a1', 'stnk.pdf', vehicle: 'a', size: smallPdf.length)]
      ..contents['a1'] = smallPdf;
    await launch(tester, server, storage: storage, at: '/settings');

    // Viewer sees read-only garage settings.
    await tapVisible(tester, find.text('Your garage'));
    expect(find.text('Only the garage owner can change the name or currency.'), findsOneWidget);
    expect(find.widgetWithText(ActionButton, 'Save changes'), findsNothing);
    await tapVisible(
      tester,
      find.byTooltip('Close').hitTestable().evaluate().isNotEmpty
          ? find.byTooltip('Close')
          : find.bySemanticsLabel('Close'),
    );

    // With one active vehicle, Documents opens its vehicle profile directly.
    await tapVisible(tester, find.text('Documents'));
    expect(find.byType(VehicleProfileScreen), findsOneWidget);

    // With multiple active vehicles in All vehicles, Documents opens Manage vehicles.
    server.vehicles = [avanza, xsr];
    await tester.pumpWidget(const SizedBox());
    await launch(tester, server, storage: storage, at: '/settings');
    await tapVisible(tester, find.text('Documents'));
    expect(find.byType(VehiclesScreen), findsOneWidget);

    // Cached file usage appears in Settings -> Sync and storage, and clearing preserves drafts.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      final store = LocalStore(storage.open, account);
      final files = AttachmentStore(store, storage.openFiles(account), budget: 10 * 1024 * 1024);
      final [cachedRow] = await files.watch(garageId).first;
      await files.keep(cachedRow, smallPdf);
      await store.saveDraft(garageId, 'a:expense', {'amount': '5000'});
      await store.close();
    });

    await launch(tester, server, storage: storage, at: '/settings');
    expect(find.textContaining('Cached files:'), findsOneWidget);
    await tapVisible(tester, find.text('Sync and storage'));
    await tapVisible(tester, find.widgetWithText(ActionButton, 'Clear cached data'));
    expect(find.textContaining('Cached data cleared'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    final restored = await tester.runAsync(() async {
      final after = LocalStore(storage.open, account);
      final draft = await after.draft(garageId, 'a:expense');
      await after.close();
      return draft;
    });
    expect(restored, {'amount': '5000'});
  });
}
