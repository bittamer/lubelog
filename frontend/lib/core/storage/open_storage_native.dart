import 'package:drift/drift.dart';

import 'local_store.dart';

/// Tests bring their own database in memory.
Future<QueryExecutor> openStorage(String name) async => throw const StorageUnavailable('not a browser');
