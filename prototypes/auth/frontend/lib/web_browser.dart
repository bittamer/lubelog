import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'browser.dart';

class WebBrowser implements Browser {
  @override
  Uri get location => Uri.parse(web.window.location.href);

  @override
  void navigate(String url) => web.window.location.assign(url);

  @override
  void replaceAddress(String path) =>
      web.window.history.replaceState(web.window.history.state, '', path);

  @override
  Iterable<String> get keys sync* {
    final storage = web.window.localStorage;
    for (var i = 0; i < storage.length; i++) {
      final key = storage.key(i);
      if (key != null) yield key;
    }
  }

  @override
  String? read(String key) => web.window.localStorage.getItem(key);

  @override
  void write(String key, String value) =>
      web.window.localStorage.setItem(key, value);

  @override
  void remove(String key) => web.window.localStorage.removeItem(key);

  @override
  void onReturn(void Function() callback) {
    web.window.addEventListener(
      'pageshow',
      (web.PageTransitionEvent event) {
        if (event.persisted) callback();
      }.toJS,
    );
    web.document.addEventListener(
      'visibilitychange',
      (web.Event _) {
        if (web.document.visibilityState == 'visible') callback();
      }.toJS,
    );
  }
}
