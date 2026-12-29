import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/router.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/sync/attachment_api.dart';
import '../../../core/sync/sync_engine.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/attachments.dart';
import 'add_files.dart';
import 'file_row.dart';

/// The files of a saved record or a vehicle. Whatever is picked here is stored at once, and what
/// storage refuses stays in the list until it fits or the owner drops it.
class AttachedFiles extends ConsumerStatefulWidget {
  const AttachedFiles({super.key, required this.owner, required this.location, required this.canAdd});
  final FileOwner owner;

  /// The address of the page these are on, which opening one returns to.
  final String location;
  final bool canAdd;

  @override
  ConsumerState<AttachedFiles> createState() => _AttachedFilesState();
}

class _AttachedFilesState extends ConsumerState<AttachedFiles> {
  late final Map<String, NewFile> _shown = ref.read(unsavedFilesProvider);
  List<NewFile> _unsaved = const [];
  bool _busy = false, _unavailable = false;

  /// The file the owner is asked about, and what came of the last try.
  String? _asked;
  bool _removing = false;
  String Function(Strings strings)? _removalProblem;

  @override
  void dispose() {
    for (final file in _unsaved) {
      _shown.remove(file.clientId);
    }
    super.dispose();
  }

  Future<void> _store(List<NewFile> files) async {
    final account = ref.read(accountIdProvider);
    if (_busy || account == null) return;
    setState(() => _busy = true);
    final store = ref.read(attachmentStoreProvider(account));
    final sync = ref.read(syncProvider(account).notifier);
    final owner = widget.owner, failed = <NewFile>[];
    var unavailable = false;
    // One by one, so those that fit are safe.
    for (final file in files) {
      try {
        await store.add(
          file,
          garageId: owner.garageId,
          vehicleId: owner.vehicleId,
          recordClientId: owner.recordClientId,
        );
        _shown.remove(file.clientId);
      } on Object catch (error) {
        unavailable |= error is StorageUnavailable;
        failed.add(file);
      }
    }
    unawaited(sync.sync(pull: false));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _unavailable = unavailable;
      _unsaved = failed;
      _shown.addAll({for (final file in failed) file.clientId: file});
    });
  }

  void _forget(NewFile file) => setState(() {
    _shown.remove(file.clientId);
    _unsaved = [..._unsaved.where((other) => other != file)];
  });

  Future<void> _remove(LocalAttachment file) async {
    final account = ref.read(accountIdProvider);
    if (_removing || account == null) return;
    setState(() {
      _removing = true;
      _removalProblem = null;
    });
    final store = ref.read(attachmentStoreProvider(account));
    final api = ref.read(attachmentApiProvider);
    String Function(Strings strings)? problem;
    try {
      if (!await store.discard(file)) {
        try {
          await api.remove(file);
        } on ApiFailure catch (failure) {
          final denied = failure.code == ApiFailure.permissionDenied;
          final settled = denied || failure.code == ApiFailure.notFound;
          // Without access the server cannot be asked, but a file it never confirmed is only here.
          if (!settled || file.syncStatus == SyncStatus.synced) {
            problem = denied ? (strings) => strings.removeFileRefused : (strings) => strings.removeFileFailed;
          }
        }
        if (problem == null) {
          await store.drop(file);
          if (mounted) unawaited(ref.read(syncProvider(account).notifier).sync(pull: false));
        }
      }
    } on Object {
      problem = (strings) => strings.syncStorage;
    }
    if (!mounted) return;
    setState(() {
      _removing = false;
      _removalProblem = problem;
      if (problem == null) _asked = null;
    });
  }

  static String? _refusal(LocalAttachment file, Strings strings) => file.syncStatus != SyncStatus.failed
      ? null
      : switch (file.lastError) {
          'vehicle_archived' => strings.refusedArchived,
          ApiFailure.permissionDenied => strings.fileRefusedAccess,
          ApiFailure.fileTooLarge => strings.fileRefusedLarge,
          SyncEngine.fileMissing => strings.fileLost,
          _ => strings.fileRefused,
        };

  static Widget? _tag(LocalAttachment file, Strings strings) => switch (file.syncStatus) {
    SyncStatus.pending => StatusTag(strings.pending, icon: SignalIcons.clock),
    SyncStatus.failed => StatusTag(strings.notAccepted, icon: SignalIcons.alert, problem: true),
    SyncStatus.synced => null,
  };

  Widget _question(LocalAttachment file, Strings strings) => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: Space.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text(strings.removeFileAsk(file.name), style: sans(15, color: Signal.of(context).ink)),
        if (_removalProblem case final problem?) Notice(problem(strings), tone: NoticeTone.problem),
        ActionPair(
          ActionButton(
            label: _removing ? strings.removing : strings.remove,
            style: ActionStyle.danger,
            onPressed: _removing ? null : () => _remove(file),
          ),
          ActionButton(
            label: strings.keep,
            style: ActionStyle.outlined,
            onPressed: _removing ? null : () => setState(() => _asked = null),
          ),
        ),
      ],
    ),
  );

  void _open(String clientId) => openFile(context, clientId, widget.location);

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final files = ref.watch(filesOfProvider(widget.owner));
    // Uploads go on while only this is open.
    if (ref.watch(accountIdProvider) case final account?) ref.watch(syncProvider(account).select((_) => null));
    Uint8List? photoOf(LocalAttachment file) => file.kind == AttachmentKind.image.value && file.file != null
        ? ref.watch(storedPhotoProvider(file.file!)).value
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FileRows(
          rows: [
            for (final file in files)
              FileRow(
                key: ValueKey(file.clientId),
                name: file.name,
                kind: AttachmentKind.fromJson(file.kind),
                size: file.size,
                photo: photoOf(file),
                problem: _refusal(file, strings),
                tag: _tag(file, strings),
                onOpen: () => _open(file.clientId),
                onRemove: _removing
                    ? null
                    : () => setState(() {
                        _asked = _asked == file.clientId ? null : file.clientId;
                        _removalProblem = null;
                      }),
                below: _asked == file.clientId ? _question(file, strings) : null,
              ),
            for (final file in _unsaved)
              FileRow(
                key: ValueKey(file.clientId),
                name: file.name,
                kind: file.kind,
                size: file.bytes.length,
                photo: file.kind == AttachmentKind.image ? file.bytes : null,
                tag: const NotStoredTag(),
                onOpen: () => _open(file.clientId),
                onRemove: _busy ? null : () => _forget(file),
              ),
          ],
        ),
        if (_unsaved.isNotEmpty) ...[
          Notice(
            _unavailable ? strings.storageUnavailable : strings.filesNotStored(_unsaved.length),
            tone: NoticeTone.problem,
          ),
          const SizedBox(height: 10),
          ActionButton(
            label: _busy ? strings.saving : strings.tryAgain,
            onPressed: _busy ? null : () => _store(_unsaved),
          ),
          const SizedBox(height: 10),
        ],
        if (widget.canAdd) AddFiles(onPicked: _busy ? null : (picked) => _store([..._unsaved, ...picked])),
      ],
    );
  }
}
