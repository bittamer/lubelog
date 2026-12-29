/// What the app asks of the web page around it. Tests and native builds get an in-memory version.
library;

export 'page_memory.dart' if (dart.library.js_interop) 'page_web.dart';
