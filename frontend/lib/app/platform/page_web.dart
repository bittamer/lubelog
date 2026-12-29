import 'dart:js_interop';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

/// Defined in web/boot.js, which needs the saved theme before Flutter starts.
@JS('odx')
external _Boot get _boot;

extension type _Boot(JSObject _) implements JSObject {
  external String? readTheme();
  external void writeTheme(String value);
  external void paintPage(String theme);
}

String? readSavedTheme() => _boot.readTheme();
void saveTheme(String value) => _boot.writeTheme(value);
void paintPage({required bool light}) => _boot.paintPage(light ? 'light' : 'dark');
void usePathUrls() => usePathUrlStrategy();

/// The origin that serves both this app and its API.
String get pageOrigin => web.window.location.origin;
