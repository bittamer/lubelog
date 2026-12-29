import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/app/design/fact_panel.dart';
import 'package:odometrix/features/auth/presentation/auth_controller.dart';
import 'package:odometrix/features/dashboard/presentation/home_screen.dart';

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
    expect(find.textContaining('Can’t open your garage'), findsOneWidget);
    expect(find.text('IDR'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);

    server.garageReachable = true;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('My garage'), findsOneWidget);
    expect(find.textContaining('Can’t open your garage'), findsNothing);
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
    await tester.runAsync(container.read(authControllerProvider.notifier).refresh);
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
}
