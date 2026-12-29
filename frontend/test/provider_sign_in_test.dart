import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/features/auth/presentation/sign_in_screen.dart';
import 'package:odometrix/features/dashboard/presentation/home_screen.dart';
import 'package:odometrix/features/settings/presentation/settings_screen.dart';

import 'support.dart';

const alsoSignOut = 'Sign out of Pocket ID too';

void main() {
  testWidgets('each mode offers exactly its own ways in', (tester) async {
    for (final (mode, provider, fields) in const [('local', 0, 2), ('hybrid', 1, 2), ('oidc', 1, 0)]) {
      await launch(tester, FakeServer(mode: mode));
      expect(providerButton, findsNWidgets(provider), reason: mode);
      expect(find.byType(TextField), findsNWidgets(fields), reason: mode);
      expect(find.text('or use a password'), findsNWidgets(mode == 'hybrid' ? 1 : 0), reason: mode);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the button carries the configured name', (tester) async {
    await launch(tester, FakeServer(mode: 'oidc')..providerName = 'Family login');
    expect(find.text('Sign in with Family login'), findsOneWidget);
    expect(find.textContaining('Pocket ID'), findsNothing);
  });

  testWidgets('the button leaves for the provider once, however often it is tapped', (tester) async {
    final server = FakeServer(mode: 'hybrid');
    await launch(tester, server);
    server.gate = Completer();
    await tester.tap(providerButton);
    await tester.pump();
    await tester.tap(find.text('Opening Pocket ID…'));
    await enterCredentials(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    server.gate!.complete();
    server.gate = null;
    await settle(tester);
    expect(page.visitedPages, ['https://id.example/authorize?state=s']);
    expect(server.requests.where((request) => request.startsWith('POST')), ['POST /api/v1/auth/oidc/login/']);
    expect(find.text('Opening Pocket ID…'), findsOneWidget);
  });

  testWidgets('the provider returns to the administration page that asked', (tester) async {
    final server = FakeServer(mode: 'oidc');
    await launch(tester, server, at: '/sign-in?next=%2Fadmin%2Faccounts%2Fuser%2F');
    await tester.tap(providerButton);
    await settle(tester);
    expect(server.returnTo, '/admin/accounts/user/');
  });

  testWidgets('a password still works beside the provider', (tester) async {
    await launch(tester, FakeServer(mode: 'hybrid'));
    await enterCredentials(tester);
    await tester.tap(signInButton);
    await settle(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('a provider outage is explained without leaving, and can be retried', (tester) async {
    final server = FakeServer(mode: 'oidc')..providerReachable = false;
    await launch(tester, server);
    await tester.tap(providerButton);
    await settle(tester);
    expect(find.textContaining('Can’t reach Pocket ID right now'), findsOneWidget);
    expect(page.visitedPages, isEmpty);
    server.reachable = false;
    await tester.tap(providerButton);
    await settle(tester);
    expect(find.textContaining('Can’t reach Odometrix'), findsOneWidget);
    server
      ..reachable = true
      ..providerReachable = true;
    await tester.tap(providerButton);
    await settle(tester);
    expect(page.visitedPages, hasLength(1));
  });

  for (final (code, en, id) in const [
    ('access_denied', 'You cancelled', 'Anda membatalkan'),
    ('not_allowed', 'isn’t allowed in here', 'tidak diizinkan'),
    ('account_disabled', 'turned off', 'dinonaktifkan'),
    ('registration_closed', 'New accounts are closed', 'Akun baru ditutup'),
    ('provider_unavailable', 'Can’t reach Pocket ID', 'tidak dapat dihubungi'),
    ('invalid_state', 'expired or was already used', 'kedaluwarsa'),
    ('invalid_response', 'couldn’t verify', 'tidak dapat memverifikasi'),
    ('signed_out', 'You’re signed out.', 'Anda sudah keluar.'),
    ('provider_still_signed_in', 'still signed in there', 'masih masuk di sana'),
  ]) {
    testWidgets('the return notice $code is explained in both languages', (tester) async {
      for (final (language, text) in [('en', en), ('id', id)]) {
        await launch(
          tester,
          FakeServer(mode: 'oidc'),
          at: '/sign-in?notice=$code',
          saved: {'language': language},
        );
        expect(find.textContaining(text), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('a new attempt clears the old notice, and unknown notices say nothing', (tester) async {
    final server = FakeServer(mode: 'hybrid');
    await launch(tester, server, at: '/sign-in?notice=access_denied');
    await enterCredentials(tester, secret: 'wrong');
    await tapVisible(tester, signInButton);
    expect(find.textContaining('You cancelled'), findsNothing);
    expect(find.textContaining('don’t match'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await launch(tester, FakeServer(mode: 'hybrid'), at: '/sign-in?notice=<b>pay%20here</b>');
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.textContaining('pay'), findsNothing);
  });

  testWidgets('a notice does not hide the app from somebody signed in', (tester) async {
    await launch(
      tester,
      FakeServer(signedIn: true, mode: 'oidc', method: 'oidc'),
      at: '/sign-in?notice=invalid_state',
    );
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('the page a visitor asked for survives the round trip', (tester) async {
    final server = FakeServer(mode: 'oidc');
    await launch(tester, server, at: '/settings/about');
    await tester.tap(providerButton);
    await settle(tester);
    expect(server.returnTo, '/settings/about');
  });

  testWidgets('an ended session returns to its page, a chosen sign-out to Home', (tester) async {
    final server = FakeServer(signedIn: true, mode: 'oidc', method: 'oidc');
    await launch(tester, server, at: '/history');
    server.signedIn = false;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.textContaining('Your session ended'), findsOneWidget);
    await tester.tap(providerButton);
    await settle(tester);
    expect(server.returnTo, '/history');
    await tester.pumpWidget(const SizedBox());

    server.signedIn = true;
    await launch(tester, server, at: '/settings');
    await tapVisible(tester, find.text('Sign out'));
    await tester.tap(providerButton);
    await settle(tester);
    expect(server.returnTo, '/');
  });

  testWidgets('only a provider session offers to end the provider’s session too', (tester) async {
    await launch(tester, FakeServer(signedIn: true, mode: 'hybrid'), at: '/settings');
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text(alsoSignOut), findsNothing);
    await tester.pumpWidget(const SizedBox());

    final server = FakeServer(signedIn: true, mode: 'hybrid', method: 'oidc');
    await launch(tester, server, at: '/settings');
    await tapVisible(tester, find.text('Sign out'));
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(page.visitedPages, isEmpty);
  });

  testWidgets('signing out of both ends the session here, then leaves for the provider', (tester) async {
    final server = FakeServer(signedIn: true, mode: 'oidc', method: 'oidc');
    await launch(tester, server, at: '/settings');
    server.reachable = false;
    await tapVisible(tester, find.text(alsoSignOut));
    expect(find.textContaining('still signed in'), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);
    server.reachable = true;
    await tapVisible(tester, find.text(alsoSignOut));
    expect(server.signedIn, isFalse);
    expect(page.visitedPages, ['http://localhost/auth/provider-logout']);
  });

  // An overflow throws, so reaching the end of each case is the check.
  for (final width in [280.0, 320.0, 360.0, 430.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('both layouts and the longest notice fit ${width.toInt()} px at ${scale}x text', (tester) async {
        for (final language in ['en', 'id']) {
          for (final mode in ['hybrid', 'oidc']) {
            final saved = {'language': language, 'theme': 'light'};
            final size = Size(width, 720);
            final server = FakeServer(mode: mode)..providerName = 'Kusumawardhani-Prawirodirdjo ID';
            const at = '/sign-in?notice=not_allowed';
            await launch(tester, server, size: size, textScale: scale, at: at, saved: saved);
            for (final button in find.byType(TextButton).evaluate()) {
              expect(button.size!.height, greaterThanOrEqualTo(46));
              expect(button.size!.width, lessThanOrEqualTo(width));
            }
            await tester.pumpWidget(const SizedBox());
          }
          final server = FakeServer(signedIn: true, mode: 'oidc', method: 'oidc');
          final saved = {'language': language, 'theme': 'dark'};
          await launch(tester, server, size: Size(width, 720), textScale: scale, at: '/settings', saved: saved);
          await tester.ensureVisible(find.textContaining('Pocket ID').last);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  }

  testWidgets('an open keyboard makes room for the fields, and closing it brings the provider back', (tester) async {
    await launch(tester, FakeServer(mode: 'hybrid'), size: const Size(360, 640));
    await tapVisible(tester, passwordField);
    tester.view.viewInsets = const FakeViewPadding(bottom: 290);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(passwordField).focusNode!.hasFocus, isTrue);
    expect(tester.getRect(usernameField).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(signInButton).bottom, lessThanOrEqualTo(640 - 290));
    expect(providerButton, findsNothing);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(providerButton, findsOneWidget);
  });

  testWidgets('a phone on its side keeps the provider within reach', (tester) async {
    await launch(tester, FakeServer(mode: 'hybrid'), size: const Size(780, 320));
    await tapVisible(tester, providerButton);
    expect(page.visitedPages, hasLength(1));
  });
}
