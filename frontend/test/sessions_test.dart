import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/features/auth/presentation/confirm_identity.dart';
import 'package:odometrix/features/auth/presentation/recovery_screen.dart';
import 'package:odometrix/features/auth/presentation/sign_in_screen.dart';
import 'package:odometrix/features/dashboard/presentation/home_screen.dart';
import 'package:odometrix/features/settings/presentation/sessions_screen.dart';

import 'support.dart';

const at = '/settings/sessions', tall = Size(412, 1400);
Finder button(String label) => find.widgetWithText(ActionButton, label);
Finder get shared => find.widgetWithText(TickRow, 'This is a shared device');
Finder get sheet => find.byType(ConfirmSheet);
Finder endOf(String device) => find.bySemanticsLabel('Sign out $device');
bool ticked(WidgetTester tester, Finder row) => tester.widget<TickRow>(row).value;

/// Requests that change something.
Iterable<String> changes(FakeServer server) => server.requests.where((request) => !request.startsWith('GET'));

void main() {
  group('shared device', () {
    testWidgets('is off by default and sent with a password', (tester) async {
      for (final choose in [false, true]) {
        final server = FakeServer();
        await launch(tester, server);
        expect(ticked(tester, shared), isFalse);
        if (choose) await tapVisible(tester, shared);
        await enterCredentials(tester);
        await tapVisible(tester, signInButton);
        expect(server.sharedDevice, choose);
        await tester.pumpWidget(const SizedBox());
      }
    });

    for (final mode in ['hybrid', 'oidc']) {
      testWidgets('is offered once in $mode mode and sent through the provider', (tester) async {
        final server = FakeServer(mode: mode);
        await launch(tester, server);
        expect(shared, findsOneWidget);
        await tapVisible(tester, shared);
        await tapVisible(tester, providerButton);
        expect(server.sharedDevice, isTrue);
        expect(page.visitedPages, hasLength(1));
      });
    }

    testWidgets('steps aside for the keyboard and is kept', (tester) async {
      final server = FakeServer(mode: 'hybrid');
      await launch(tester, server, size: const Size(360, 640));
      await tapVisible(tester, shared);
      await tapVisible(tester, passwordField);
      tester.view.viewInsets = const FakeViewPadding(bottom: 290);
      await tester.pumpAndSettle();
      expect(shared, findsNothing);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(ticked(tester, shared), isTrue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 290);
      await enterCredentials(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(server.sharedDevice, isTrue);
    });
  });

  group('recovery link', () {
    testWidgets('waits for a tap, then opens Home and leaves the history', (tester) async {
      final server = FakeServer(mode: 'oidc')..recoveryToken = 'once';
      final browser = FakeBrowser(tester);
      await launch(tester, server, at: '/auth/recovery?token=once');
      expect(find.byType(RecoveryScreen), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(changes(server), isEmpty);

      await tapVisible(tester, button('Use recovery link'));
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(browser.address, '/');
      expect(changes(server), ['POST /api/v1/auth/recovery/']);
    });

    testWidgets('that is spent or empty says so and leads to sign-in', (tester) async {
      for (final link in ['/auth/recovery?token=spent', '/auth/recovery']) {
        final server = FakeServer(mode: 'oidc');
        await launch(tester, server, at: link);
        if (link.contains('token')) await tapVisible(tester, button('Use recovery link'));
        expect(find.textContaining('expired or was already used'), findsOneWidget);
        expect(button('Use recovery link'), findsNothing);
        await tapVisible(tester, button('Go to sign in'));
        expect(find.byType(SignInScreen), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('survives a lost connection', (tester) async {
      final server = FakeServer()..recoveryToken = 'once';
      await launch(tester, server, at: '/auth/recovery?token=once');
      server.reachable = false;
      await tapVisible(tester, button('Use recovery link'));
      expect(find.textContaining('Can’t reach Odometrix'), findsOneWidget);
      server.reachable = true;
      await tapVisible(tester, button('Use recovery link'));
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('is never offered by the app itself', (tester) async {
      for (final mode in ['local', 'hybrid', 'oidc']) {
        await launch(tester, FakeServer(mode: mode));
        expect(find.textContaining(RegExp('recover', caseSensitive: false)), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('sessions', () {
    testWidgets('are listed from Settings, with this device marked and safe', (tester) async {
      final server = FakeServer(signedIn: true);
      await launch(tester, server, at: '/settings', size: tall);
      await tapVisible(tester, find.text('Sessions and security'));
      expect(find.text('Chrome on Android'), findsOneWidget);
      expect(find.text('Active now'), findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
      expect(find.text('Shared device'), findsOneWidget);
      expect(find.text('Last seen Dec 27, 2026 8:12\u00a0AM'), findsOneWidget);
      expect(endOf('Chrome on Android'), findsNothing);
      expect(endOf('Firefox on Linux'), findsOneWidget);
    });

    testWidgets('are named and dated in Indonesian', (tester) async {
      final server = FakeServer(signedIn: true)..sessions.add(device('s4', '', method: 'recovery'));
      await launch(tester, server, at: at, size: tall, saved: {'language': 'id'});
      expect(find.text('Safari di iPhone'), findsOneWidget);
      expect(find.text('Terakhir aktif 27 Des 2026 08.12'), findsOneWidget);
      expect(find.text('Perangkat tidak dikenal'), findsOneWidget);
      expect(find.text('Tautan pemulihan'), findsOneWidget);
    });

    testWidgets('end one by one, or all but this one', (tester) async {
      final server = FakeServer(signedIn: true);
      await launch(tester, server, at: at, size: tall);
      await tapVisible(tester, endOf('Firefox on Linux'));
      expect(find.text('Firefox on Linux is signed out.'), findsOneWidget);
      expect(find.text('Firefox on Linux'), findsNothing);
      expect(find.text('Safari on iPhone'), findsOneWidget);
      await tapVisible(tester, button('Sign out other devices'));
      expect(find.text('Your other devices are signed out.'), findsOneWidget);
      expect(find.textContaining('on this device only'), findsOneWidget);
      expect(button('Sign out other devices'), findsNothing);
      expect(sheet, findsNothing);
    });

    testWidgets('one that ended by itself counts as signed out', (tester) async {
      final server = FakeServer(signedIn: true);
      await launch(tester, server, at: at, size: tall);
      server.sessions = [server.sessions.first];
      await tapVisible(tester, endOf('Safari on iPhone'));
      expect(find.text('Safari on iPhone is signed out.'), findsOneWidget);
    });

    testWidgets('that cannot be loaded offer another try', (tester) async {
      final server = FakeServer(signedIn: true);
      await launch(tester, server, at: '/settings', size: tall);
      server.reachable = false;
      await tapVisible(tester, find.text('Sessions and security'));
      expect(find.textContaining('Can’t open your devices'), findsOneWidget);
      server.reachable = true;
      await tapVisible(tester, button('Try again'));
      expect(find.text('Chrome on Android'), findsOneWidget);
    });

    testWidgets('a failed sign-out admits that nothing changed', (tester) async {
      final server = FakeServer(signedIn: true);
      await launch(tester, server, at: at, size: tall);
      server.reachable = false;
      await tapVisible(tester, button('Sign out other devices'));
      expect(find.textContaining('nothing changed'), findsOneWidget);
      expect(server.sessions, hasLength(3));
    });
  });

  group('recent proof', () {
    testWidgets('is asked for once, then the action runs by itself', (tester) async {
      final server = FakeServer(signedIn: true)..proven = false;
      await launch(tester, server, at: at, size: tall);
      await tapVisible(tester, button('Sign out other devices'));
      expect(sheet, findsOneWidget);
      expect(server.sessions, hasLength(3));

      await tester.enterText(find.descendant(of: sheet, matching: find.byType(TextField)), 'wrong');
      await tapVisible(tester, button('Continue'));
      expect(find.textContaining('That password isn’t right'), findsOneWidget);
      expect(server.sessions, hasLength(3));

      await tester.enterText(find.descendant(of: sheet, matching: find.byType(TextField)), password);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(sheet, findsNothing);
      expect(server.sessions, hasLength(1));
      expect(find.text('Your other devices are signed out.'), findsOneWidget);
    });

    for (final way in ['Cancel', 'the browser’s Back']) {
      testWidgets('$way changes nothing', (tester) async {
        final server = FakeServer(signedIn: true)..proven = false;
        final browser = FakeBrowser(tester);
        await launch(tester, server, at: '/settings', size: tall);
        await tapVisible(tester, find.text('Sessions and security'));
        final length = browser.length;
        await tapVisible(tester, endOf('Safari on iPhone'));
        expect(browser.address, '$at/confirm');
        way == 'Cancel' ? await tapVisible(tester, button('Cancel')) : await browser.back();
        await settle(tester);
        expect(sheet, findsNothing);
        expect(browser.address, at);
        expect(browser.length, length + 1); // Only the way forward again.
        expect(find.text('You didn’t confirm, so nothing changed.'), findsOneWidget);
        expect(server.sessions, hasLength(3));
        expect(changes(server), ['DELETE /api/v1/auth/sessions/s3/']);
        // The page is ready for another go.
        await tapVisible(tester, endOf('Safari on iPhone'));
        expect(sheet, findsOneWidget);
      });
    }

    testWidgets('comes from the provider for an account without a password', (tester) async {
      final server = FakeServer(signedIn: true, mode: 'oidc', method: 'oidc')..proven = false;
      await launch(tester, server, at: at, size: tall);
      expect(find.text('New password'), findsNothing);
      await tapVisible(tester, button('Sign out other devices'));
      expect(find.byType(TextField), findsNothing);

      server.providerReachable = false;
      await tapVisible(tester, button('Confirm with Pocket ID'));
      expect(find.textContaining('Can’t reach Pocket ID right now'), findsOneWidget);
      server.providerReachable = true;
      await tapVisible(tester, button('Confirm with Pocket ID'));
      expect(server.returnTo, at);
      expect(page.visitedPages, ['https://id.example/authorize?prompt=login']);
      expect(server.sessions, hasLength(3));
    });

    testWidgets('offers both ways when both would do', (tester) async {
      final server = FakeServer(signedIn: true, mode: 'hybrid')
        ..proven = false
        ..linked = true;
      await launch(tester, server, at: at, size: tall);
      await tapVisible(tester, button('Sign out other devices'));
      expect(button('Continue'), findsOneWidget);
      expect(button('Confirm with Pocket ID'), findsOneWidget);
    });

    testWidgets('a recovery session without either way says what to do', (tester) async {
      final server = FakeServer(signedIn: true, mode: 'oidc', method: 'recovery')..proven = false;
      await launch(tester, server, at: at, size: tall);
      await tapVisible(tester, button('Sign out other devices'));
      expect(find.textContaining('new recovery link'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tapVisible(tester, button('Cancel'));
      expect(server.sessions, hasLength(3));
    });

    for (final (outcome, text) in const [
      ('confirmed', 'You’re confirmed'),
      ('access_denied', 'You didn’t confirm'),
      ('different_account', 'different Pocket ID account'),
      ('not_reauthenticated', 'couldn’t verify'),
      ('provider_unavailable', 'Can’t reach Pocket ID'),
    ]) {
      testWidgets('coming back with $outcome is explained', (tester) async {
        final server = FakeServer(signedIn: true, mode: 'oidc', method: 'oidc');
        await launch(tester, server, at: '$at?identity=$outcome', size: tall);
        expect(find.byType(SessionsScreen), findsOneWidget);
        expect(find.textContaining(text), findsOneWidget);
        expect(changes(server), isEmpty);
        // The next action replaces the old message.
        await tapVisible(tester, button('Sign out other devices'));
        expect(find.textContaining(text), findsNothing);
      });
    }

    testWidgets('an invented outcome says nothing', (tester) async {
      final server = FakeServer(signedIn: true, mode: 'oidc', method: 'oidc');
      await launch(tester, server, at: '$at?identity=pay%20here', size: tall);
      expect(find.byType(Notice), findsNothing);
    });
  });

  group('password', () {
    Finder field() => find.byType(TextField);

    testWidgets('changes after proof, and signs others out unless told not to', (tester) async {
      for (final endOthers in [true, false]) {
        final server = FakeServer(signedIn: true)..proven = false;
        await launch(tester, server, at: at, size: tall);
        final others = find.widgetWithText(TickRow, 'Sign out other devices too');
        expect(ticked(tester, others), isTrue);
        if (!endOthers) await tapVisible(tester, others);
        await tester.enterText(field(), 'another-Passphrase-77');
        await tapVisible(tester, button('Change password'));
        await tester.enterText(find.descendant(of: sheet, matching: field()), password);
        await tapVisible(tester, button('Continue'));
        expect(find.text('Your password is changed.'), findsOneWidget);
        expect(tester.widget<TextField>(field()).controller!.text, isEmpty);
        expect(server.bodies['password'], {'new_password': 'another-Passphrase-77', 'revoke_others': endOthers});
        expect(server.sessions, hasLength(endOthers ? 1 : 3));
        // The answer brought a new token, so the next change goes through at once.
        server.requests.clear();
        await tapVisible(tester, find.byType(TickRow));
        await tester.enterText(field(), 'yet-another-Passphrase-9');
        await tapVisible(tester, button('Change password'));
        expect(changes(server), ['POST /api/v1/auth/password/']);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('that is refused keeps the entry and says what to do', (tester) async {
      final server = FakeServer(signedIn: true);
      await launch(tester, server, at: at, size: tall);
      await tapVisible(tester, button('Change password'));
      expect(changes(server), isEmpty);
      await tester.enterText(field(), 'short');
      await tapVisible(tester, button('Change password'));
      expect(find.textContaining('Choose a longer'), findsOneWidget);
      expect(tester.widget<TextField>(field()).controller!.text, 'short');
      expect(find.text('Your password is changed.'), findsNothing);
      expect(server.sessions, hasLength(3));
    });
  });

  testWidgets('an open keyboard leaves the confirmation in view', (tester) async {
    final server = FakeServer(signedIn: true)..proven = false;
    await launch(tester, server, at: at, size: const Size(360, 640));
    await tapVisible(tester, button('Sign out other devices'));
    await tapVisible(tester, find.descendant(of: sheet, matching: find.byType(TextField)));
    tester.view.viewInsets = const FakeViewPadding(bottom: 290);
    await tester.pumpAndSettle();
    final field = tester.getRect(find.descendant(of: sheet, matching: find.byType(TextField)));
    expect(field.top, greaterThanOrEqualTo(0));
    expect(field.bottom, lessThanOrEqualTo(640 - 290));
    await tapVisible(tester, button('Continue'));
    expect(tester.getRect(button('Continue')).bottom, lessThanOrEqualTo(640 - 290));
  });
}
