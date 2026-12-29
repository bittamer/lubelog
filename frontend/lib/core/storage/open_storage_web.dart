import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

import 'local_store.dart';

/// Named after their content, which frontend/web-assets.sha256 pins. tools/build-web.sh fails when
/// these two disagree with it.
const _sqlite = 'sqlite3.fec1762150ee.wasm', _worker = 'drift_worker.cebb509de894.js';

/// SQLite in the browser's private file system, or nothing. WasmDatabase.open would settle for
/// IndexedDB without a word, where a failed save can look saved and an earlier database goes missing.
Future<QueryExecutor> openStorage(String name) async {
  final browser = await WasmDatabase.probe(
    sqlite3Uri: Uri.parse(_sqlite),
    driftWorkerUri: Uri.parse(_worker),
    databaseName: name,
  );
  const safe = [WasmStorageImplementation.opfsShared, WasmStorageImplementation.opfsLocks];
  for (final storage in safe) {
    if (browser.availableStorages.contains(storage)) return browser.open(storage, name);
  }
  throw StorageUnavailable('missing ${browser.missingFeatures.map((feature) => feature.name).join(', ')}');
}
