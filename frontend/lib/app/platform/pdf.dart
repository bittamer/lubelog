/// Turns the pages of a PDF into pictures. Tests and native builds get an in-memory version.
library;

export 'pdf_memory.dart' if (dart.library.js_interop) 'pdf_web.dart';
