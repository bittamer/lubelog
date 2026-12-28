/// What the app needs from the browser, kept behind an interface so tests run without one.
abstract interface class Browser {
  /// The current address, including the fragment.
  Uri get location;

  /// Leaves the app for the provider.
  void navigate(String url);

  /// Changes the visible address without adding a history entry.
  void replaceAddress(String path);

  Iterable<String> get keys;
  String? read(String key);
  void write(String key, String value);
  void remove(String key);

  /// Calls [callback] when the page returns from the back/forward cache or becomes visible.
  void onReturn(void Function() callback);
}
