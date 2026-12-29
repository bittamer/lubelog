import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

/// Defined in web/boot.js, which needs the saved theme and language before Flutter starts.
@JS('odx')
external _Boot get _boot;

extension type _Boot(JSObject _) implements JSObject {
  external String? read(String name);
  external void write(String name, String value);
  external void forget(String name);
  external String? timeZone();
  external void paintPage(String theme, String language);
}

String? readPreference(String name) => _boot.read(name);
void savePreference(String name, String value) => _boot.write(name, value);
void forgetPreference(String name) => _boot.forget(name);

/// The browser's time zone, such as Asia/Jakarta, or null when it does not say.
String? get timeZone => _boot.timeZone();

/// Whether the browser promises not to clear this origin's storage by itself. With [ask], request
/// that first. Null when the browser has no such promise to give.
Future<bool?> keepsStorage({required bool ask}) async {
  try {
    final storage = web.window.navigator.storage;
    if ((await storage.persisted().toDart).toDart) return true;
    return ask && (await storage.persist().toDart).toDart;
  } on Object {
    return null;
  }
}

void paintPage({required bool light, required String language}) => _boot.paintPage(light ? 'light' : 'dark', language);
void usePathUrls() => usePathUrlStrategy();
void openLink(String url) => web.window.open(url, '_blank', 'noopener,noreferrer');

/// Leave the app for another page in this tab, such as the identity provider.
void visitPage(String url) {
  // Back may wake this page exactly as it was, still waiting to leave. Start it afresh instead.
  web.window.addEventListener(
    'pageshow',
    ((web.PageTransitionEvent event) {
      if (event.persisted) web.window.location.reload();
    }).toJS,
  );
  web.window.location.assign(url);
}

/// The same without leaving this page in the history, so that Back does not lead forward again.
void replacePage(String url) => web.window.location.replace(url);

/// Let the owner choose or take a photo. Null when they cancel. A file over [maxBytes] is not read,
/// so its bytes are null. Naming the types makes iOS convert its own format to JPEG.
Future<({int size, Uint8List? bytes})?> pickPhoto({required int maxBytes}) {
  final done = Completer<({int size, Uint8List? bytes})?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/jpeg,image/png,image/webp';
  input.style.display = 'none';

  Future<void> read() async {
    try {
      final file = input.files?.item(0);
      if (file == null) return done.complete();
      final bytes = file.size > maxBytes ? null : (await file.arrayBuffer().toDart).toDart.asUint8List();
      done.complete((size: file.size, bytes: bytes));
    } on Object catch (error, trace) {
      done.completeError(error, trace);
    } finally {
      input.remove();
    }
  }

  input
    ..addEventListener('change', ((web.Event _) => unawaited(read())).toJS)
    ..addEventListener(
      'cancel',
      ((web.Event _) {
        input.remove();
        done.complete();
      }).toJS,
    );
  // Safari forgets an input that is not part of the page.
  web.document.body!.append(input);
  input.click();
  return done.future;
}

/// Call [listener] whenever the browser gets a connection back. Returns a way to stop that.
void Function() onOnline(void Function() listener) {
  final handler = ((web.Event _) => listener()).toJS;
  web.window.addEventListener('online', handler);
  return () => web.window.removeEventListener('online', handler);
}

/// Do what the browser's Back button does. False when there is no browser to ask.
bool stepBack() {
  web.window.history.back();
  return true;
}

/// The origin that serves both this app and its API.
String get pageOrigin => web.window.location.origin;
