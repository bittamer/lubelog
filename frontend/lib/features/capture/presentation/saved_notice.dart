import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../history/domain/timeline.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicles.dart';

/// Only new entries get Undo. Keep the submitted values and file IDs, never the bytes.
void confirmSaved(ScaffoldMessengerState messenger, String account, String id, NewRecord? entry, Set<String> files) =>
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: _Saved(account, id, entry, files)));

class _Saved extends ConsumerStatefulWidget {
  const _Saved(this.account, this.id, this.entry, this.files);
  final String account, id;
  final NewRecord? entry;
  final Set<String> files;

  @override
  ConsumerState<_Saved> createState() => _SavedState();
}

class _SavedState extends ConsumerState<_Saved> {
  bool _busy = false;

  Future<void> _undo() async {
    if (_busy || ref.read(accountIdProvider) != widget.account) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final strings = Strings.of(context);
    final account = widget.account;
    final container = ProviderScope.containerOf(context, listen: false);
    String message;
    try {
      await ref.read(syncProvider(account).notifier).undo(widget.entry!, widget.id, widget.files);
      message = strings.entryRemoved;
    } on Object catch (error) {
      message = switch (error) {
        RecordChanged() || ApiFailure(code: 'stale_record') => strings.recordChanged,
        ApiFailure(code: ApiFailure.permissionDenied || 'vehicle_archived') => strings.recordRefused,
        _ => strings.undoUnconfirmed,
      };
    }
    if (!messenger.mounted || container.read(accountIdProvider) != account) return;
    if (mounted) messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(accountIdProvider) != widget.account) return const SizedBox.shrink();
    final strings = Strings.of(context);
    final record = ref.watch(timelineProvider).value?.where((record) => record.clientId == widget.id).firstOrNull;
    final signal = Signal.of(context);
    final taken = record?.takenTitles ?? '';
    return Row(
      spacing: 11,
      children: [
        if (!_busy) SignalIcon(SignalIcons.check, color: signal.action),
        Expanded(
          child: Text(
            _busy
                ? strings.removing
                : taken.isNotEmpty
                ? strings.careTaken(taken)
                : record?.syncStatus == SyncStatus.synced
                ? strings.saved
                : strings.savedHere,
          ),
        ),
        if (widget.entry != null && !_busy)
          TextButton(
            onPressed: _undo,
            style: TextButton.styleFrom(foregroundColor: signal.action),
            child: Text(strings.undoSave),
          ),
      ],
    );
  }
}
