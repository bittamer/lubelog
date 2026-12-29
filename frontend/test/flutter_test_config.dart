import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Load the real fonts, so widths, overflow checks and goldens match the app.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final MapEntry(key: family, value: files) in const {
    'Barlow': ['Barlow-Regular', 'Barlow-Medium', 'Barlow-SemiBold'],
    'Barlow Condensed': ['BarlowCondensed-SemiBold'],
  }.entries) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(File('assets/fonts/$file.ttf').readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
  await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  await testMain();
}
