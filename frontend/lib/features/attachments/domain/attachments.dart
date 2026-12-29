import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/sync/attachment_api.dart';
import '../../garage/data/garage_repository.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicles.dart';

/// Every photo and PDF of the signed-in account's garage, oldest first. Those still waiting for the
/// server are among them.
final attachmentsProvider = StreamProvider.autoDispose<List<LocalAttachment>>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return const Stream.empty();
  final garage = ref.watch(personalGarageProvider(account).select((garage) => garage.value?.id));
  if (garage == null) return const Stream.empty();
  return ref.watch(attachmentStoreProvider(account)).watch(garage);
});

/// What a file belongs to: a record, or without one the vehicle itself.
typedef FileOwner = ({String garageId, String vehicleId, String? recordClientId});

final filesOfProvider = Provider.autoDispose.family<List<LocalAttachment>, FileOwner>(
  (ref, owner) => [
    ...?ref
        .watch(attachmentsProvider)
        .value
        ?.where(
          (file) => owner.recordClientId == null
              ? file.recordClientId == null && file.vehicleId == owner.vehicleId
              : file.recordClientId == owner.recordClientId,
        ),
  ],
);

/// Picked files that storage does not have, by the ID they will get. A form registers its own here,
/// so that the page that shows a file finds them, and takes them out again when it goes.
final unsavedFilesProvider = Provider<Map<String, NewFile>>((ref) => {});

typedef OpenedFile = ({String name, AttachmentKind kind, Uint8List bytes});

/// A file to look at: from the form that has it, from this device or from the server, in this order.
/// Throws an [ApiFailure] when none of them can tell.
final openedFileProvider = FutureProvider.autoDispose.family<OpenedFile, String>((ref, clientId) async {
  if (ref.watch(unsavedFilesProvider)[clientId] case final file?) {
    return (name: file.name, kind: file.kind, bytes: file.bytes);
  }
  final account = ref.watch(accountIdProvider);
  if (account == null) throw const ApiFailure(ApiFailure.notAuthenticated);
  final store = ref.watch(attachmentStoreProvider(account));
  final api = ref.watch(attachmentApiProvider);
  final sync = ref.watch(syncProvider(account).notifier);
  // Sync refreshes the garage. Reopen only when its identity changes, not on every refresh.
  final garageId = await ref.watch(personalGarageProvider(account).selectAsync((garage) => garage.id));
  var file = await store.find(garageId, clientId);
  if (file == null) {
    // Opened by its address before this device ever heard of it.
    if (!ref.mounted) throw const ApiFailure(ApiFailure.notAuthenticated);
    await sync.sync(pull: false);
    file = await store.find(garageId, clientId);
  }
  if (file == null) {
    if (!ref.mounted) throw const ApiFailure(ApiFailure.notAuthenticated);
    if (ref.read(syncProvider(account)).problem != null) throw const ApiFailure(ApiFailure.unreachable);
    throw const ApiFailure(ApiFailure.notFound);
  }
  var bytes = await store.read(file, opened: true);
  if (bytes == null) {
    bytes = await api.content(file);
    await store.keep(file, bytes);
  }
  return (name: file.name, kind: AttachmentKind.fromJson(file.kind), bytes: bytes);
});

/// The bytes of a stored photo for its small picture, by the name of the file that holds them. It
/// never asks the server.
final storedPhotoProvider = FutureProvider.autoDispose.family<Uint8List?, String>((ref, file) {
  final account = ref.watch(accountIdProvider);
  final attachment = ref.read(attachmentsProvider).value?.where((other) => other.file == file).firstOrNull;
  if (account == null || attachment == null) return null;
  return ref.watch(attachmentStoreProvider(account)).read(attachment);
});

/// Where the least settled of [files] stands.
SyncStatus worstOf(Iterable<LocalAttachment> files) => files.fold(
  SyncStatus.synced,
  (worst, file) => worst == SyncStatus.failed || file.syncStatus == SyncStatus.synced ? worst : file.syncStatus,
);
