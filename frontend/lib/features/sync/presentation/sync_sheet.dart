import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/protection.dart';
import '../../../core/storage/attachment_store.dart';
import '../../history/domain/timeline.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/conflicts.dart';
import '../domain/sync_controller.dart';
import 'sync_indicator.dart';

/// Where sync stands, and a way to try it now.
class SyncSheet extends ConsumerStatefulWidget {
  const SyncSheet({super.key, required this.state});
  final GoRouterState state;

  @override
  ConsumerState<SyncSheet> createState() => _SyncSheetState();
}

class _SyncSheetState extends ConsumerState<SyncSheet> {
  bool _clearing = false;
  bool? _cleared;

  Future<void> _clear(String account) async {
    setState(() => _clearing = true);
    try {
      _cleared = await ref.read(attachmentStoreProvider(account)).clearCopies();
    } on Object {
      _cleared = false;
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountIdProvider);
    final sync = account == null ? const SyncState() : ref.watch(syncProvider(account));
    final (:waiting, :refused, files: unsent, :cached) = ref.watch(syncCountsProvider).value ?? noCounts;
    final attention = ref.watch(attentionProvider);
    final attentionCount = attention.total > refused ? attention.total : refused;
    final last = ref.watch(lastSyncedProvider).value;
    final kept = ref.watch(storageProtectionProvider).value;
    final formats = ref.watch(formatsProvider);
    void openAttention() {
      final from = beneathSheet(widget.state);
      Router.neglect(context, () => openForm(context, Routes.attention, from));
    }

    String status(Strings strings) => switch (sync) {
      SyncState(syncing: true) => strings.syncing,
      SyncState(problem: SyncProblem.unreachable) => strings.syncOffline,
      SyncState(problem: SyncProblem.storage) => strings.syncStorage,
      SyncState(problem: SyncProblem.version) => strings.syncVersion,
      _ => waiting + refused > 0 || last == null ? strings.syncWaiting : strings.syncDone,
    };
    return SheetFrame(
      state: widget.state,
      title: (strings) => strings.sync,
      builder: (context, strings, close) => [
        FactPanel(
          facts: {
            strings.syncStatus: status(strings),
            strings.pendingRecords: '${waiting + refused - unsent}',
            strings.pendingFiles: '$unsent',
            if (cached > 0) strings.cachedFiles: formats.fileSize(cached),
            if (refused > 0) strings.syncRefusedCount: '$refused',
            if (attentionCount > 0) strings.needsAttention: '$attentionCount',
            strings.syncLast: last == null ? strings.never : formats.moment(last),
            if (kept != null) strings.storage: kept ? strings.storageKept : strings.storageEvictable,
          },
        ),
        const SizedBox(height: Space.sm),
        ActionRow(
          leading: attentionCount > 0 ? SignalIcons.alert : SignalIcons.check,
          title: strings.needsAttention,
          subtitle: strings.needsAttentionHint(attentionCount),
          trailing: SignalIcons.right,
          onPressed: openAttention,
        ),
        const SizedBox(height: 14),
        for (final help in [
          if (sync.problem == SyncProblem.unreachable && last != null) strings.syncCopy,
          if (sync.problem == SyncProblem.version) strings.otherVersion,
          if (waiting > 0) strings.syncSafe,
          if (refused > 0) strings.syncRefusedHelp,
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(help, style: sans(15, color: Signal.of(context).muted)),
          ),
        ActionButton(
          label: sync.syncing ? strings.syncing : strings.syncNow,
          style: waiting + refused > 0 ? ActionStyle.filled : ActionStyle.outlined,
          onPressed: sync.syncing || _clearing || account == null
              ? null
              : () {
                  setState(() => _cleared = null);
                  ref.read(syncProvider(account).notifier).sync(refusedToo: true);
                },
        ),
        const SizedBox(height: Space.lg),
        if (_cleared == false)
          Notice(strings.clearFailed, tone: NoticeTone.problem)
        else
          Text(
            _cleared == true && last == null ? strings.clearDone : strings.clearHelp,
            style: sans(15, color: Signal.of(context).muted),
          ),
        const SizedBox(height: Space.sm),
        ActionButton(
          label: strings.clearCopies,
          style: ActionStyle.outlined,
          onPressed: sync.syncing || _clearing || account == null ? null : () => _clear(account),
        ),
      ],
    );
  }
}
