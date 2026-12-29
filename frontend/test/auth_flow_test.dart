import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/features/auth/presentation/ignition_dial.dart';
import 'package:odometrix/features/auth/presentation/sign_in_screen.dart';
import 'package:odometrix/features/dashboard/presentation/home_screen.dart';
import 'package:odometrix/features/settings/presentation/settings_screen.dart';

import 'support.dart';

void main() {
  testWidgets('an anonymous visitor signs in, reaches Home and signs out', (tester) async {
    final server = FakeServer();
    await launch(tester, server);
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    await enterCredentials(tester);
    await tester.tap(signInButton);
    await settle(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
    await openSettings(tester);
    expect(find.text('Sari Wulandari'), findsOneWidget);
    expect(find.text('Installation administrator'), findsOneWidget);
    expect(server.requests, contains('GET /api/v1/me/'));

    await tapVisible(tester, find.text('Sign out'));
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.textContaining('session ended'), findsNothing);
    expect(server.signedIn, isFalse);
    expect(tester.widget<TextField>(passwordField).controller!.text, isEmpty);
  });

  testWidgets('a returning owner goes straight to Home', (tester) async {
    await launch(tester, FakeServer(signedIn: true));
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);
  });

  testWidgets('an account without a display name shows its username', (tester) async {
    final server = FakeServer(signedIn: true);
    server.user = {...server.user, 'display_name': '', 'is_administrator': false};
    await launch(tester, server);
    await openSettings(tester);
    expect(find.text('sari'), findsNWidgets(2));
    expect(find.text('Installation administrator'), findsNothing);
  });

  testWidgets('only an administrator finds the way to the administration', (tester) async {
    final server = FakeServer(signedIn: true);
    await launch(tester, server);
    await openSettings(tester);
    await tapVisible(tester, find.text('Administration'));
    expect(page.visitedPages, ['/admin/']);
    await tester.pumpWidget(const SizedBox());

    server.user = {...server.user, 'is_administrator': false};
    await launch(tester, server);
    await openSettings(tester);
    expect(find.text('Administration'), findsNothing);
  });

  testWidgets('a visitor from the administration returns there after signing in', (tester) async {
    await launch(tester, FakeServer(), at: '/sign-in?next=%2Fadmin%2Faccounts%2Fuser%2F');
    expect(page.visitedPages, isEmpty);
    await enterCredentials(tester);
    await tester.tap(signInButton);
    await settle(tester);
    expect(page.visitedPages, ['/admin/accounts/user/']);
    expect(find.byType(HomeScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());

    // Signed in since, for example in another tab.
    await launch(tester, FakeServer(signedIn: true), at: '/sign-in?next=%2Fadmin%2F');
    expect(page.visitedPages.toSet(), {'/admin/'});
    await tester.pumpWidget(const SizedBox());

    for (final elsewhere in ['https://evil.example/admin/', '//evil.example', '/vehicles', '/administrator']) {
      final address = '/sign-in?next=${Uri.encodeQueryComponent(elsewhere)}';
      await launch(tester, FakeServer(signedIn: true), at: address);
      expect(page.visitedPages, isEmpty, reason: elsewhere);
      expect(find.byType(HomeScreen), findsOneWidget, reason: elsewhere);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a wrong password explains itself and keeps the entries', (tester) async {
    final semantics = tester.ensureSemantics();
    await launch(tester, FakeServer());
    await enterCredentials(tester, secret: 'wrong');
    await tester.tap(signInButton);
    await settle(tester);

    final message = find.textContaining('don’t match');
    expect(message, findsOneWidget);
    expect(tester.getSemantics(message).flagsCollection.isLiveRegion, isTrue);
    expect(tester.widget<TextField>(usernameField).controller!.text, 'sari');
    final field = tester.widget<TextField>(passwordField);
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.controller!.selection, const TextSelection(baseOffset: 0, extentOffset: 5));

    await tester.enterText(passwordField, password);
    await tester.tap(signInButton);
    await settle(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('empty fields are caught before a request', (tester) async {
    final server = FakeServer();
    await launch(tester, server);
    await tester.tap(signInButton);
    await settle(tester);
    expect(find.text('Enter your username and password.'), findsOneWidget);
    expect(tester.widget<TextField>(usernameField).focusNode!.hasFocus, isTrue);
    expect(server.requests, isNot(contains('POST /api/v1/auth/login/')));
  });

  testWidgets('the keyboard alone completes a sign-in', (tester) async {
    await launch(tester, FakeServer());
    await tester.tap(usernameField);
    await tester.pump();
    tester.testTextInput.enterText('sari');
    expect(tester.testTextInput.setClientArgs!['inputAction'], 'TextInputAction.next');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(tester.widget<TextField>(passwordField).focusNode!.hasFocus, isTrue);

    tester.testTextInput.enterText(password);
    expect(tester.testTextInput.setClientArgs!['inputAction'], 'TextInputAction.done');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('password managers and phone keyboards get the right hints', (tester) async {
    await launch(tester, FakeServer());
    final name = tester.widget<TextField>(usernameField);
    expect(name.autofillHints, [AutofillHints.username]);
    expect(name.textCapitalization, TextCapitalization.none);
    expect(name.autocorrect, isFalse);
    expect(tester.widget<TextField>(passwordField).autofillHints, [AutofillHints.password]);
  });

  testWidgets('Show reveals the password and Hide covers it again', (tester) async {
    await launch(tester, FakeServer());
    expect(tester.widget<TextField>(passwordField).obscureText, isTrue);
    await tester.tap(find.text('Show'));
    await tester.pump();
    expect(tester.widget<TextField>(passwordField).obscureText, isFalse);
    await tester.tap(find.text('Hide'));
    await tester.pump();
    expect(tester.widget<TextField>(passwordField).obscureText, isTrue);
  });

  testWidgets('a second tap while signing in sends nothing more', (tester) async {
    final server = FakeServer();
    await launch(tester, server);
    await enterCredentials(tester);
    server.gate = Completer();
    await tester.tap(signInButton);
    await tester.pump();
    expect(find.text('Signing in…'), findsOneWidget);
    await tester.tap(find.text('Signing in…'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    server.gate!.complete();
    server.gate = null;
    await settle(tester);
    expect(server.requests.where((r) => r == 'POST /api/v1/auth/login/'), hasLength(1));
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('losing the connection at sign-in is not blamed on the password', (tester) async {
    final server = FakeServer();
    await launch(tester, server);
    await enterCredentials(tester);
    server.reachable = false;
    await tester.tap(signInButton);
    await settle(tester);
    expect(find.textContaining('Can’t reach Odometrix'), findsOneWidget);
    expect(find.textContaining('don’t match'), findsNothing);
  });

  testWidgets('a failed sign-out admits the session is still open', (tester) async {
    final server = FakeServer(signedIn: true);
    await launch(tester, server);
    await openSettings(tester);
    server.reachable = false;
    await tapVisible(tester, find.text('Sign out'));
    expect(find.textContaining('still signed in'), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);

    server.reachable = true;
    await tapVisible(tester, find.text('Sign out'));
    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('a session that ended in the background returns to sign-in and says why', (tester) async {
    final server = FakeServer(signedIn: true);
    await launch(tester, server);
    server.signedIn = false;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.text('Your session ended. Sign in again to continue.'), findsOneWidget);
  });

  testWidgets('coming back while offline keeps Home open', (tester) async {
    final server = FakeServer(signedIn: true);
    await launch(tester, server);
    server.reachable = false;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('a token replaced by another tab is refreshed once and the action succeeds', (tester) async {
    final server = FakeServer(signedIn: true);
    await launch(tester, server);
    await openSettings(tester);
    server
      ..replaceToken()
      ..requests.clear();
    await tapVisible(tester, find.text('Sign out'));
    expect(server.requests, ['POST /api/v1/auth/logout/', 'GET /api/v1/auth/session/', 'POST /api/v1/auth/logout/']);
    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('an unreachable server at start can be retried', (tester) async {
    final server = FakeServer(signedIn: true)..reachable = false;
    await launch(tester, server);
    expect(find.textContaining('Can’t reach Odometrix'), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);
    server.reachable = true;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('the needle sweeps while signing in, and jumps with reduced motion', (tester) async {
    double needle() => tester
        .widgetList<CustomPaint>(find.descendant(of: find.byType(IgnitionDial), matching: find.byType(CustomPaint)))
        .map((paint) => paint.painter)
        .whereType<DialPainter>()
        .single
        .position;

    for (final reduced in [false, true]) {
      final server = FakeServer();
      await launch(tester, server, reducedMotion: reduced);
      await enterCredentials(tester);
      expect(needle(), 0);
      server.gate = Completer();
      await tester.tap(signInButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(needle(), reduced ? 1 : allOf(greaterThan(0), lessThan(1)));
      server.gate!.complete();
      await settle(tester);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
