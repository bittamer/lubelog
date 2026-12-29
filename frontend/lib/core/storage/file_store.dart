import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'open_files.dart' as platform;

/// Attachment bytes on this device, one file each, outside the database. Names are chosen by
/// `AttachmentStore` and never used twice, so a file never changes once it is there.
abstract interface class FileStore {
  /// Returns only once every byte is in storage and reads back the same. Throws otherwise.
  Future<void> write(String name, Uint8List bytes);

  /// Null when there is no such file.
  Future<Uint8List?> read(String name);
  Future<void> delete(String name);

  /// The files written at least [age] ago.
  Future<List<String>> olderThan(Duration age);
}

/// Accounts that share a browser never share a folder.
typedef OpenFiles = FileStore Function(String accountId);
final openFilesProvider = Provider<OpenFiles>((ref) => platform.openFiles);
