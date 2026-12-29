import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'file_store.dart';
import 'local_store.dart';

FileStore openFiles(String accountId) => _BrowserFiles('files-$accountId');

/// Files in the browser's private file system, beside the database. Safari before version 26 can
/// write there only from a worker, through a synchronous handle, so every browser takes that way.
/// The script travels with the app as text, so an offline launch cannot miss it.
class _BrowserFiles implements FileStore {
  _BrowserFiles(this._folder);
  final String _folder;

  static const _script = '''
const folderOf = async name =>
  (await navigator.storage.getDirectory()).getDirectoryHandle(name, { create: true });
const missing = error => error.name === 'NotFoundError';
const actions = {
  async write(folder, name, bytes) {
    const file = await folder.getFileHandle(name, { create: true });
    try {
      const access = await file.createSyncAccessHandle();
      try {
        await access.truncate(0);
        for (let at = 0; at < bytes.length;) {
          const written = access.write(bytes.subarray(at), { at });
          if (!(written > 0)) throw new DOMException('Nothing was written', 'QuotaExceededError');
          at += written;
        }
        await access.flush();
        const stored = new Uint8Array(await access.getSize());
        access.read(stored, { at: 0 });
        if (stored.length !== bytes.length || stored.some((byte, at) => byte !== bytes[at]))
          throw new Error('The stored file differs');
      } finally {
        await access.close();
      }
    } catch (error) {
      await folder.removeEntry(name).catch(() => {});
      throw error;
    }
  },
  async read(folder, name) {
    try {
      const file = await (await folder.getFileHandle(name)).getFile();
      return new Uint8Array(await file.arrayBuffer());
    } catch (error) {
      if (missing(error)) return null;
      throw error;
    }
  },
  async remove(folder, name) {
    await folder.removeEntry(name).catch(error => { if (!missing(error)) throw error; });
  },
  async olderThan(folder, _, __, age) {
    const found = [];
    for await (const [name, entry] of folder.entries())
      if (Date.now() - (await entry.getFile()).lastModified >= age) found.push(name);
    return found;
  },
};
onmessage = async ({ data: { id, action, folder, name, bytes, age } }) => {
  try {
    if (!navigator.storage?.getDirectory || !globalThis.FileSystemFileHandle?.prototype.createSyncAccessHandle)
      return postMessage({ id, unavailable: true });
    postMessage({ id, result: await actions[action](await folderOf(folder), name, bytes, age) });
  } catch (error) {
    postMessage({ id, error: String(error) });
  }
};
''';

  static web.Worker? _worker;
  static final _waiting = <int, Completer<JSAny?>>{};
  static int _last = 0;

  static web.Worker _start() {
    final source = web.Blob([_script.toJS].toJS, web.BlobPropertyBag(type: 'text/javascript'));
    final address = web.URL.createObjectURL(source);
    final worker = web.Worker(address.toJS);
    worker
      ..onmessage = ((web.MessageEvent event) {
        final answer = event.data! as _Answer;
        final done = _waiting.remove(answer.id);
        if (answer.unavailable ?? false) {
          done?.completeError(const StorageUnavailable('no private files'));
        } else if (answer.error case final error?) {
          done?.completeError(StateError(error));
        } else {
          done?.complete(answer.result);
        }
      }).toJS
      ..onerror = ((web.Event event) {
        // Nothing can be said about what it was doing. The next call starts another.
        _worker = null;
        worker.terminate();
        final lost = [..._waiting.values];
        _waiting.clear();
        for (final done in lost) {
          done.completeError(StateError('The file worker stopped'));
        }
      }).toJS;
    return worker;
  }

  Future<JSAny?> _ask(String action, {String name = '', Uint8List? bytes, Duration? age}) {
    final id = ++_last, done = Completer<JSAny?>();
    _waiting[id] = done;
    (_worker ??= _start()).postMessage(
      _Request(id: id, action: action, folder: _folder, name: name, bytes: bytes?.toJS, age: age?.inMilliseconds),
    );
    return done.future;
  }

  @override
  Future<void> write(String name, Uint8List bytes) => _ask('write', name: name, bytes: bytes);

  @override
  Future<Uint8List?> read(String name) async => (await _ask('read', name: name) as JSUint8Array?)?.toDart;

  @override
  Future<void> delete(String name) => _ask('remove', name: name);

  @override
  Future<List<String>> olderThan(Duration age) async => [
    for (final name in ((await _ask('olderThan', age: age))! as JSArray<JSString>).toDart) name.toDart,
  ];
}

extension type _Request._(JSObject _) implements JSObject {
  external factory _Request({int id, String action, String folder, String name, JSUint8Array? bytes, int? age});
}

extension type _Answer._(JSObject _) implements JSObject {
  external int get id;
  external bool? get unavailable;
  external String? get error;
  external JSAny? get result;
}
