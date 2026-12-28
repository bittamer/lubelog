import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:web/web.dart' as web;

/// Attachment bytes in the origin private file system, outside SQLite.
class FileStore {
  FileStore(this.storage);
  final String storage;

  Future<web.FileSystemDirectoryHandle> _directory() async {
    final root = await web.window.navigator.storage.getDirectory().toDart;
    return root
        .getDirectoryHandle(
          storage == 'opfs' ? 'attachments' : 'attachments-$storage',
          web.FileSystemGetDirectoryOptions(create: true),
        )
        .toDart;
  }

  /// Completes only after the bytes were committed and read back intact.
  Future<void> write(String id, Uint8List bytes, String expectedSha256) async {
    final directory = await _directory();
    final handle = await directory
        .getFileHandle(id, web.FileSystemGetFileOptions(create: true))
        .toDart;
    // Bytes go to a swap file that replaces the target only when close resolves.
    final writable = await handle.createWritable().toDart;
    try {
      await writable.write(bytes.toJS).toDart;
      await writable.close().toDart;
    } catch (_) {
      try {
        await writable.abort().toDart;
      } catch (_) {
        // Already errored or closed.
      }
      rethrow;
    }
    final stored = await read(id);
    if (stored == null || sha256.convert(stored).toString() != expectedSha256) {
      throw StateError('Stored file does not match the captured file');
    }
  }

  Future<Uint8List?> read(String id) async {
    try {
      final handle = await (await _directory()).getFileHandle(id).toDart;
      final file = await handle.getFile().toDart;
      return (await file.arrayBuffer().toDart).toDart.asUint8List();
    } catch (error) {
      if ((error as JSObject).isA<web.DOMException>() &&
          (error as web.DOMException).name == 'NotFoundError') {
        return null;
      }
      rethrow;
    }
  }

  Future<void> delete(String id) async {
    if ((await list()).contains(id)) {
      await (await _directory()).removeEntry(id).toDart;
    }
  }

  Future<List<String>> list() async {
    final names = <String>[];
    final iterator = (await _directory()).callMethod<JSObject>('keys'.toJS);
    while (true) {
      final next = await iterator
          .callMethod<JSPromise<JSObject>>('next'.toJS)
          .toDart;
      if ((next['done'] as JSBoolean).toDart) return names;
      names.add((next['value'] as JSString).toDart);
    }
  }
}
