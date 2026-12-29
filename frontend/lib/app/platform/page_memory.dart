/// What a browser would have kept. Tests clear and inspect these.
final savedPreferences = <String, String>{};
final openedLinks = <String>[];
final visitedPages = <String>[];
void Function()? browserBack;

String? readPreference(String name) => savedPreferences[name];
void savePreference(String name, String value) => savedPreferences[name] = value;
void paintPage({required bool light, required String language}) {}
void usePathUrls() {}
void openLink(String url) => openedLinks.add(url);
void visitPage(String url) => visitedPages.add(url);

bool stepBack() {
  browserBack?.call();
  return browserBack != null;
}

/// The origin that serves both this app and its API.
String get pageOrigin => 'http://localhost';
