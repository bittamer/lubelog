import 'dart:js_interop';

// Implemented in web/boot.js.
@JS('proto.read')
external String? _read(String key);
@JS('proto.write')
external void _write(String key, String value);
@JS('proto.themeColor')
external void _themeColor(String css);
@JS('proto.loadReport')
external String _loadReport();
@JS('proto.startCadence')
external void _startCadence();
@JS('proto.stopCadence')
external String _stopCadence();
@JS('proto.publish')
external void _publish(String name, String json);

String? readSetting(String key) => _read(key);
void writeSetting(String key, String value) => _write(key, value);
Map<String, String> launchOptions() => Uri.base.queryParameters;
void setThemeColor(int argb) => _themeColor('#${(argb & 0xffffff).toRadixString(16).padLeft(6, '0')}');
String loadReport() => _loadReport();
void startCadence() => _startCadence();
String stopCadence() => _stopCadence();
void publish(String name, String json) => _publish(name, json);
