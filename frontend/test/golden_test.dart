import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Compare sign-in with docs/design/auth-signin.html and the rest with docs/design/app-shell.html. Update with "flutter test --update-goldens".
void main() {
  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('sign-in, ${theme.name}', (tester) async {
      await launch(tester, FakeServer(), theme: theme);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/sign-in-${theme.name}.png'));

      await enterCredentials(tester, secret: 'wrong');
      await tester.tap(signInButton);
      await settle(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/sign-in-wrong-${theme.name}.png'));
    });

    for (final (name, mode, at, size) in const [
      ('sign-in-hybrid', 'hybrid', '/', Size(412, 844)),
      ('sign-in-oidc', 'oidc', '/', Size(412, 844)),
      ('sign-in-cancelled', 'oidc', '/sign-in?notice=access_denied', Size(412, 844)),
      ('sign-in-refused-280', 'hybrid', '/sign-in?notice=not_allowed', Size(280, 844)),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        await launch(
          tester,
          FakeServer(mode: mode),
          theme: theme,
          at: at,
          size: size,
        );
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    testWidgets('settings in a provider session, ${theme.name}', (tester) async {
      final server = FakeServer(signedIn: true, mode: 'hybrid', method: 'oidc');
      await launch(tester, server, theme: theme, at: '/settings', size: const Size(412, 1240));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/settings-provider-${theme.name}.png'));
    });

    for (final (name, at, size) in const [
      ('home', '/', Size(412, 844)),
      ('history', '/history', Size(412, 844)),
      ('settings', '/settings', Size(412, 1100)),
      ('about', '/settings/about', Size(412, 1400)),
      ('add', '/stats/add', Size(412, 844)),
      ('selector', '/care/choose-vehicle', Size(412, 844)),
      ('home-wide', '/', Size(1180, 720)),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        await launch(tester, FakeServer(signedIn: true), theme: theme, at: at, size: size);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    testWidgets('settings on the narrowest phone in Indonesian, ${theme.name}', (tester) async {
      await launch(
        tester,
        FakeServer(signedIn: true),
        at: '/settings',
        size: const Size(280, 1200),
        saved: {'language': 'id', 'theme': theme.name},
      );
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/settings-id-280-${theme.name}.png'));
    });
  }
}
