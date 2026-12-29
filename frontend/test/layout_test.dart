import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/features/auth/presentation/ignition_dial.dart';

import 'support.dart';

void main() {
  // An overflow throws, so reaching the end of each case is the check.
  for (final width in [280.0, 320.0, 360.0, 393.0, 430.0]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('fits ${width.toInt()} px at ${scale}x text', (tester) async {
        final server = FakeServer();
        server.user = {...server.user, 'display_name': 'Raden Ajeng Maharani Kusumawardhani-Prawirodirdjo'};
        server.garage = {...server.garage, 'name': 'Garasi Keluarga Besar Kusumawardhani-Prawirodirdjo di Yogyakarta'};
        await launch(tester, server, size: Size(width, 720), textScale: scale);
        await enterCredentials(tester, secret: 'wrong');
        await tester.ensureVisible(signInButton);
        await tester.tap(signInButton);
        await settle(tester);
        expect(find.textContaining('don’t match'), findsOneWidget);

        await tester.enterText(passwordField, password);
        await tester.ensureVisible(signInButton);
        await tester.tap(signInButton);
        await settle(tester);
        await tester.ensureVisible(find.text('Sign out'));
        expect(tester.getSize(find.widgetWithText(TextButton, 'Sign out')).height, greaterThanOrEqualTo(48));
      });
    }
  }

  testWidgets('an open keyboard leaves both fields and the button in view', (tester) async {
    await launch(tester, FakeServer(), size: const Size(360, 640));
    expect(find.byType(IgnitionDial), findsOneWidget);
    await tester.tap(passwordField);
    tester.view.viewInsets = const FakeViewPadding(bottom: 290);
    await tester.pumpAndSettle();
    expect(find.byType(IgnitionDial), findsNothing);
    expect(tester.widget<TextField>(passwordField).focusNode!.hasFocus, isTrue);
    expect(tester.getRect(usernameField).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(signInButton).bottom, lessThanOrEqualTo(640 - 290));
  });

  testWidgets('wide windows keep a phone-width column', (tester) async {
    await launch(tester, FakeServer(), size: const Size(1280, 800));
    expect(tester.getSize(signInButton).width, lessThanOrEqualTo(420));
  });
}
