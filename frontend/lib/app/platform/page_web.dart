import 'dart:js_interop';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

/// Defined in web/boot.js, which needs the saved theme and language before Flutter starts.
@JS('odx')
external _Boot get _boot;

extension type _Boot(JSObject _) implements JSObject {
  external String? read(String name);
  external void write(String name, String value);
  external void paintPage(String theme, String language);
}

String? readPreference(String name) => _boot.read(name);
void savePreference(String name, String value) => _boot.write(name, value);
void paintPage({required bool light, required String language}) => _boot.paintPage(light ? 'light' : 'dark', language);
void usePathUrls() => usePathUrlStrategy();
void openLink(String url) => web.window.open(url, '_blank', 'noopener,noreferrer');

/// Do what the browser's Back button does. False when there is no browser to ask.
bool stepBack() {
  web.window.history.back();
  return true;
}

/// The origin that serves both this app and its API.
String get pageOrigin => web.window.location.origin;
