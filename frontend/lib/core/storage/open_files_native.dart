import 'dart:typed_data';

import 'file_store.dart';
import 'local_store.dart';

/// Tests bring their own files in memory.
FileStore openFiles(String accountId) => const _NoFiles();

class _NoFiles implements FileStore {
  const _NoFiles();
  static const _why = StorageUnavailable('not a browser');

  @override
  Future<void> write(String name, Uint8List bytes) async => throw _why;
  @override
  Future<Uint8List?> read(String name) async => null;
  @override
  Future<void> delete(String name) async {}
  @override
  Future<List<String>> olderThan(Duration age) async => const [];
}
