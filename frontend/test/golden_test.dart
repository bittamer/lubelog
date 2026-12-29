import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Compare with docs/design/auth-signin.html. Update with "flutter test --update-goldens".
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

    testWidgets('home, ${theme.name}', (tester) async {
      await launch(tester, FakeServer(signedIn: true), theme: theme);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/home-${theme.name}.png'));
    });
  }
}
