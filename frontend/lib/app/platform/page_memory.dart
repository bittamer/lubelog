String? _theme;

String? readSavedTheme() => _theme;
void saveTheme(String value) => _theme = value;
void paintPage({required bool light}) {}
void usePathUrls() {}

/// The origin that serves both this app and its API.
String get pageOrigin => 'http://localhost';
