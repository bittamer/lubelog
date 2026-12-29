/// Opens the database behind a [LocalStore]. Only browsers have one so far.
library;

export 'open_storage_native.dart' if (dart.library.js_interop) 'open_storage_web.dart';
