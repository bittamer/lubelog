import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/core/api/generated/odometrix_api.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/features/auth/presentation/auth_controller.dart';
import 'package:odometrix/features/auth/presentation/sign_in_screen.dart';
import 'package:odometrix/features/dashboard/presentation/home_screen.dart';
import 'package:odometrix/features/history/presentation/record_row.dart';
import 'package:odometrix/features/sync/domain/sync_controller.dart';
import 'package:odometrix/features/sync/presentation/sync_indicator.dart';

import 'support.dart';

Finder button(String label) => find.widgetWithText(TextButton, label);
final indicator = find.byType(SyncIndicator);

final _now = DateTime(2026, 12, 29, 14, 5);
final _pictured = {...avanza, 'photo_version': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0009'};

FakeServer _garage({List<Map<String, Object?>>? vehicles, List<Map<String, Object?>>? records}) => FakeServer(
  signedIn: true,
  vehicles: vehicles ?? [_pictured, xsr, vario],
  records:
      records ??
      [
        readingRecord('1', at: local(12, 14, 8, 20), value: '18742.0'),
        readingRecord('2', vehicle: 'a', at: local(11, 30, 17, 41), value: '48612.0'),
        readingRecord('3', vehicle: 'v', at: local(12, 2, 7, 12), value: '40000.0'),
        readingRecord('4', vehicle: 'v', at: local(11, 9, 18, 30), value: '39612.0'),
        readingRecord('5', vehicle: 'v', at: local(11, 1, 9, 5), value: '39480.0'),
      ],
)..photos['a'] = smallPhoto;

/// Close the app and open it again in the same browser.
Future<void> reopen(
  WidgetTester tester,
  FakeServer server,
  FakeStorage storage, {
  String at = '/',
  DateTime? now,
  Map<String, String> also = const {},
}) async {
  final saved = {...page.savedPreferences, ...also};
  await tester.pumpWidget(const SizedBox());
  await launch(tester, server, storage: storage, at: at, now: now ?? _now, saved: saved);
}

/// Visit once with a connection, then lose the server.
Future<(FakeServer, FakeStorage)> visited(WidgetTester tester, [FakeServer? garage]) async {
  final server = garage ?? _garage(), storage = FakeStorage();
  await launch(tester, server, storage: storage, now: _now);
  server
    ..reachable = false
    ..requests.clear();
  return (server, storage);
}

void main() {
  testWidgets('foreground polling picks up a second device and backs off without an online event', (tester) async {
    final server = _garage(vehicles: [xsr], records: []);
    await launch(tester, server, at: '/history', now: _now);
    expect(server.cursors, [null]);
    server.recordsReachable = false;
    await tester.pump(SyncController.pollInterval);
    await settle(tester);
    expect(server.cursors, [null, 'page-1']);
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(server.cursors, hasLength(3));
    server
      ..recordsReachable = true
      ..records = [readingRecord('other')];
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(server.cursors, hasLength(3));
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(server.cursors, [null, 'page-1', 'page-1', 'page-1']);
    expect(find.byType(RecordRow), findsOneWidget);
    expect(server.requests.where((r) => r.endsWith('/records/') || r.endsWith('/attachments/')), isEmpty);
  });

  testWidgets('a hidden page waits for resume and refreshes from its last cursor', (tester) async {
    final server = _garage(vehicles: [xsr], records: []);
    await launch(tester, server, at: '/history', now: _now);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(SyncController.pollInterval);
    expect(server.cursors, [null]);
    server.records = [readingRecord('other')];
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(server.cursors, [null, 'page-1']);
    expect(find.byType(RecordRow), findsOneWidget);
  });

  testWidgets('the whole garage opens without the server, and vehicles can be switched', (tester) async {
    final (server, storage) = await visited(tester);
    await reopen(tester, server, storage);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('2 active'), findsOneWidget);
    expect(find.text('My garage'), findsOneWidget);
    await showPhotos(tester);
    expect(find.byType(Image), findsOneWidget, reason: 'the small photo is here too');
    expect(indicator, findsOneWidget);
    expect(find.textContaining('Can’t'), findsNothing);

    await tapVisible(tester, button('XSR 155'));
    expect(find.bySemanticsLabel(RegExp('Odometer: 18,742')), findsOneWidget);
    await tapVisible(tester, button('History'));
    expect(find.byType(RecordRow), findsOneWidget);
    await tapVisible(tester, button('XSR 155'));
    await tapVisible(tester, find.descendant(of: find.byType(BottomSheet), matching: button('Avanza')));
    expect(find.text('48,612\u00a0km'), findsOneWidget);
    expect(find.text('18,742\u00a0km'), findsNothing);
    await openSettings(tester);
    expect(find.text('Sari Wulandari'), findsOneWidget);
  });

  testWidgets('a reading logged after an offline start goes out when the server is back', (tester) async {
    final (server, storage) = await visited(tester, _garage(vehicles: [xsr]));
    await reopen(tester, server, storage);
    await tapVisible(tester, button('Add').last);
    await tapVisible(tester, button('Odometer'));
    await tester.enterText(find.byType(TextField).first, '18900');
    await tapVisible(tester, button('Save reading'));
    expect(find.text('Pending'), findsOneWidget);

    // Something changed on another device meanwhile.
    server
      ..reachable = true
      ..vehicles = [
        {...xsr, 'name': 'XSR 155 Sport'},
      ];
    for (final listener in page.onlineListeners.toList()) {
      listener();
    }
    await settle(tester);
    expect(find.text('Pending'), findsNothing);
    expect(indicator, findsNothing);
    expect(find.text('XSR 155 Sport'), findsWidgets);
    expect(server.readings, hasLength(1));
  });

  testWidgets('a server that hangs does not hold up the garage, and its answer still counts', (tester) async {
    final (server, storage) = await visited(tester);
    server
      ..reachable = true
      ..gate = Completer();
    await reopen(tester, server, storage);
    expect(find.text('2 active'), findsOneWidget);
    expect(indicator, findsOneWidget);
    server.signedIn = false; // Ended from another device.
    server.gate!.complete();
    server.gate = null;
    await settle(tester);
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.textContaining('Your session ended'), findsOneWidget);

    server.reachable = false;
    await reopen(tester, server, storage);
    expect(find.byType(HomeScreen), findsNothing, reason: 'an ended session opens nothing');
    expect(find.text('Can’t reach Odometrix. Check your connection.'), findsOneWidget);
  });

  testWidgets('the copy locks after the time the server allowed, and opens again with it', (tester) async {
    final (server, storage) = await visited(tester);
    await reopen(tester, server, storage, now: _now.add(const Duration(days: 29, hours: 23)));
    expect(find.byType(HomeScreen), findsOneWidget);
    await reopen(tester, server, storage, now: _now.add(const Duration(days: 30)));
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.textContaining('its copy of your garage is locked'), findsOneWidget);
    server.reachable = true;
    await tapVisible(tester, button('Try again'));
    expect(find.text('2 active'), findsOneWidget);
  });

  testWidgets('what opens the copy later holds no secret', (tester) async {
    await visited(tester);
    final account = jsonDecode(page.savedPreferences['account']!) as Map<String, Object?>;
    expect(account.keys, {
      'until',
      'user',
      'mode',
      'provider',
      'through_provider',
      'can_use_password',
      'can_use_provider',
    });
    expect('${page.savedPreferences}', isNot(contains('token-')));
  });

  testWidgets('a shared device keeps no way in and leaves no copies', (tester) async {
    final server = _garage()..sharedDevice = true, storage = FakeStorage();
    await launch(tester, server, storage: storage, now: _now);
    expect(find.text('2 active'), findsOneWidget);
    expect(page.savedPreferences.containsKey('account'), isFalse);
    expect(storage.rows('local_photos'), isEmpty);
    expect(storage.rows('local_meta').map((row) => row['name']), isNot(contains('vehicles')));
    server.signedIn = false;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(storage.rows(), isEmpty);
    server.reachable = false;
    await reopen(tester, server, storage);
    expect(find.byType(HomeScreen), findsNothing);
  });

  testWidgets('signing out clears the copies and keeps what never reached the server', (tester) async {
    final server = _garage(), storage = FakeStorage();
    await saveOffline(storage, '18900');
    server.refusals['POST readings'] = (
      409,
      {'code': 'vehicle_archived', 'detail': '', 'field_errors': <String, Object?>{}},
    );
    await launch(tester, server, storage: storage, now: _now);
    expect(storage.rows(), hasLength(3));
    await openSettings(tester);
    await tapVisible(tester, find.text('Sign out'));
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(storage.rows().map((row) => row['client_id']), ['mine']);
    expect(storage.rows('local_photos'), isEmpty);
    expect(storage.rows('local_meta'), isEmpty);
    server.reachable = false;
    await reopen(tester, server, storage);
    expect(find.byType(HomeScreen), findsNothing);

    server.reachable = true;
    await tapVisible(tester, button('Try again'));
    await enterCredentials(tester);
    await tester.tap(signInButton);
    await settle(tester);
    await tapVisible(tester, button('History'));
    expect(find.text('Not accepted'), findsOneWidget);
    expect(find.text('18,742\u00a0km'), findsOneWidget);
  });

  testWidgets('another account that opens this browser offline sees only its own copies', (tester) async {
    final (server, storage) = await visited(tester);
    server
      ..reachable = true
      ..user = {...server.user, 'id': 'budi', 'username': 'budi', 'display_name': 'Budi'}
      ..vehicles = [ioniq]
      ..records = [];
    await reopen(tester, server, storage);
    server.reachable = false;
    await reopen(tester, server, storage);
    expect(find.text('Ioniq 5'), findsWidgets);
    expect(find.text('No odometer reading yet'), findsOneWidget);
    expect(find.text('Avanza'), findsNothing);
  });

  group('missing is not empty', () {
    testWidgets('a garage that was never here is not called empty', (tester) async {
      final server = _garage()..garageReachable = false;
      final (_, storage) = await visited(tester, server);
      for (final at in ['/', '/vehicles', '/add']) {
        await reopen(tester, server, storage, at: at);
        expect(find.textContaining('Your vehicles aren’t on this device yet'), findsWidgets, reason: at);
        expect(find.text('No vehicles yet'), findsNothing);
      }
      server
        ..reachable = true
        ..garageReachable = true;
      await reopen(tester, server, storage);
      expect(find.text('2 active'), findsOneWidget);
    });

    testWidgets('an empty garage is still called empty without the server', (tester) async {
      final (server, storage) = await visited(tester, _garage(vehicles: [], records: []));
      await reopen(tester, server, storage);
      expect(find.text('No vehicles yet'), findsOneWidget);
      expect(find.textContaining('aren’t on this device'), findsNothing);
      await tapVisible(tester, button('History'));
      expect(find.text('Nothing logged yet'), findsOneWidget);
    });

    testWidgets('a vehicle whose records never came says so, and one without any says that', (tester) async {
      final server = _garage(vehicles: [xsr], records: [])..recordsReachable = false;
      final (_, storage) = await visited(tester, server);
      await reopen(tester, server, storage);
      expect(find.textContaining('your earlier records aren’t here yet'), findsOneWidget);
      expect(find.text('No odometer reading yet'), findsNothing);
      expect(find.text('Nothing logged yet'), findsNothing);

      server
        ..reachable = true
        ..recordsReachable = true;
      await reopen(tester, server, storage);
      server.reachable = false;
      await reopen(tester, server, storage);
      expect(find.text('No odometer reading yet'), findsOneWidget);
      expect(find.text('Nothing logged yet'), findsOneWidget);
      expect(find.textContaining('aren’t here yet'), findsNothing);
    });
  });

  group('archived history', () {
    testWidgets('marks partial months offline, and loads all of them with one tap', (tester) async {
      final (server, storage) = await visited(tester);
      await reopen(tester, server, storage, at: '/history');
      expect(find.byType(RecordRow), findsNWidgets(2));
      expect(find.text('Partial'), findsNWidgets(2));
      expect(find.textContaining('Counted Dec 29, 2026 2:05'), findsOneWidget);
      await tapVisible(tester, button('1 record isn’t on this device'));
      expect(find.textContaining('Vario 125’s records load once you’re connected'), findsOneWidget);
      expect(find.byType(RecordRow), findsNWidgets(2));

      server.reachable = true;
      await tapVisible(tester, button('2 records aren’t on this device'));
      expect(find.byType(RecordRow), findsNWidgets(5));
      expect(find.text('Partial'), findsNothing);
      expect(find.textContaining('Counted'), findsNothing);

      // From now on they open without the server too.
      server.reachable = false;
      await reopen(tester, server, storage, at: '/history');
      expect(find.byType(RecordRow), findsNWidgets(5));
      expect(find.text('Partial'), findsNothing);
    });

    testWidgets('one active vehicle has no gaps of others', (tester) async {
      final (server, storage) = await visited(tester, _garage(vehicles: [xsr, vario]));
      await reopen(tester, server, storage, at: '/history');
      expect(find.byType(RecordRow), findsOneWidget);
      expect(find.text('Partial'), findsNothing);
    });

    testWidgets('opens from the archived vehicle, says what is missing and loads on its own later', (tester) async {
      final (server, storage) = await visited(tester);
      await reopen(tester, server, storage, at: '/vehicles/v');
      expect(find.text('3 records'), findsOneWidget);
      await tapVisible(tester, button('History').first);
      expect(find.textContaining('These records aren’t on this device yet'), findsOneWidget);
      expect(find.textContaining('3 records aren’t on this device. Counted'), findsOneWidget);
      expect(find.byType(RecordRow), findsNothing);
      expect(find.text('Nothing logged yet'), findsNothing);

      server.reachable = true;
      await tester.pump(SyncController.longestRetry);
      await settle(tester);
      expect(find.byType(RecordRow), findsNWidgets(3));
      expect(find.textContaining('aren’t on this device'), findsNothing);
    });

    testWidgets('an archived vehicle without records asks for nothing', (tester) async {
      final server = _garage(records: []);
      await launch(tester, server, at: '/vehicles/v/history', now: _now);
      expect(find.text('Nothing logged yet'), findsOneWidget);
      expect(server.requests.where((request) => request.endsWith('/records/')), isEmpty);
    });

    testWidgets('months nobody counted may be partial, and History says so', (tester) async {
      final storage = FakeStorage(), server = _garage();
      await saveOffline(storage, '18900');
      server.recordsReachable = false;
      await launch(tester, server, storage: storage, at: '/history', now: _now);
      expect(find.byType(RecordRow), findsOneWidget);
      expect(find.textContaining('some months may be partial'), findsOneWidget);
    });

    testWidgets('a phone in another time zone never doubts a complete history', (tester) async {
      final (server, storage) = await visited(tester, _garage(vehicles: [xsr]));
      final store = LocalStore(storage.open, '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001');
      final summary = (await tester.runAsync(() => store.watchSummary().first))!;
      await tester.runAsync(
        () => store.keepSummary(
          HistorySummary.fromJson({
            ...summary.toJson(),
            'months': [
              {'vehicle_id': 'x', 'month': '2027-01', 'records': 1},
            ],
          }),
        ),
      );
      await tester.runAsync(store.close);
      await reopen(tester, server, storage, at: '/history');
      expect(find.text('Partial'), findsNothing);
      expect(find.text('January 2027'), findsNothing);
    });
  });

  group('keeping storage', () {
    testWidgets('is requested after the first sync, once a week, and shown in the sync sheet', (tester) async {
      final server = _garage(), storage = FakeStorage();
      await launch(tester, server, storage: storage, now: _now);
      expect(page.storageRequests, 0, reason: 'this browser has no such promise');
      for (final (day, requests, at) in [(0, 1, '/'), (6, 0, '/'), (7, 1, '/sync')]) {
        final saved = {...page.savedPreferences};
        await tester.pumpWidget(const SizedBox());
        final now = _now.add(Duration(days: day));
        await launch(tester, server, storage: storage, now: now, saved: saved, at: at, storageKept: false);
        expect(page.storageRequests, requests, reason: 'day $day');
      }
      expect(find.text('The browser may clear it'), findsOneWidget);
    });
  });

  testWidgets('the sync sheet says that this is a copy', (tester) async {
    final (server, storage) = await visited(tester);
    await reopen(tester, server, storage, at: '/history/sync');
    expect(find.text('Can’t reach Odometrix'), findsOneWidget);
    expect(find.textContaining('you see this device’s copy'), findsOneWidget);
  });

  testWidgets('an unreadable account in the browser is ignored', (tester) async {
    final (server, storage) = await visited(tester);
    for (final broken in ['', '{}', '{"until":"soon"}', 'null']) {
      await reopen(tester, server, storage, also: {'account': broken});
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
    }
  });

  test('the wait for an answer matches the service worker', () {
    expect(AuthController.patience, const Duration(milliseconds: 2500));
  });
}
