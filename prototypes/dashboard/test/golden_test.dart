import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix_dashboard_prototype/shell.dart';

import 'support.dart';

/// Full dashboards in both themes. Rendered on Linux, so compare on Linux.
/// Update with: flutter test --update-goldens test/golden_test.dart
void main() {
  setUpAll(loadFonts);

  for (final theme in ['dark', 'light']) {
    for (final (name, options, height) in [
      ('overview', <String, String>{}, 1500.0),
      ('vehicle', {'vehicle': 'xsr'}, 1760.0),
    ]) {
      testWidgets('$name in $theme', (tester) async {
        await open(tester, options: {'theme': theme, ...options}, size: Size(402, height));
        await expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name-$theme.png'));
      });
    }
  }
}
