import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix_dashboard_prototype/shell.dart';
import 'package:odometrix_dashboard_prototype/state.dart';

Future<void> loadFonts() async {
  Future<ByteData> read(String f) async => ByteData.sublistView(await File('assets/fonts/$f.ttf').readAsBytes());
  for (final (family, files) in [
    ('Barlow', ['Barlow-Regular', 'Barlow-Medium', 'Barlow-SemiBold']),
    ('Barlow Condensed', ['BarlowCondensed-Medium', 'BarlowCondensed-SemiBold']),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(read(f));
    }
    await loader.load();
  }
}

/// Opens the app at a phone size. Layout errors fail the test.
Future<ProtoState> open(
  WidgetTester tester, {
  Map<String, String> options = const {},
  Size size = const Size(402, 844),
  double text = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final state = ProtoState(options);
  await tester.pumpWidget(PrototypeApp(state));
  await tester.pumpAndSettle();
  return state;
}
