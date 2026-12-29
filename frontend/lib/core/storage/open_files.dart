/// The files behind `AttachmentStore`. Only browsers have them so far.
library;

export 'open_files_native.dart' if (dart.library.js_interop) 'open_files_web.dart';
