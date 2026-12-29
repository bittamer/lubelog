import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../attachments/domain/attachments.dart';
import '../../history/domain/timeline.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/sync_controller.dart';

/// What the header has to say about sync.
typedef SyncSignal = ({int waiting, int refused, bool unreachable, bool storage, bool syncing});

/// Records and files the server has not confirmed.
final syncCountsProvider = Provider.autoDispose<({int waiting, int refused})>((ref) {
  int count(SyncStatus status) => [
    ...?ref.watch(timelineProvider).value?.map((record) => record.syncStatus),
    ...?ref.watch(attachmentsProvider).value?.map((file) => file.syncStatus),
  ].where((other) => other == status).length;
  return (waiting: count(SyncStatus.pending), refused: count(SyncStatus.failed));
});

/// Null while there is nothing to say. That includes a record on its way out for the first time, so
/// an ordinary save online shows nothing.
final syncSignalProvider = Provider.autoDispose<SyncSignal?>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return null;
  final state = ref.watch(syncProvider(account));
  final counts = ref.watch(syncCountsProvider);
  final late = counts.waiting > 0 && !state.syncing;
  if (state.problem == null && counts.refused == 0 && !late) return null;
  return (
    waiting: counts.waiting,
    refused: counts.refused,
    unreachable: state.problem == SyncProblem.unreachable,
    storage: state.problem == SyncProblem.storage,
    syncing: state.syncing,
  );
});

/// A small way into the sync sheet. It stays out of the header while everything is synced.
class SyncIndicator extends StatelessWidget {
  const SyncIndicator(this.signal, {super.key, required this.onPressed});
  final SyncSignal signal;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Signal.of(context);
    final strings = Strings.of(context);
    final refused = signal.refused > 0;
    final color = refused ? colors.bad : colors.muted;
    final count = refused ? signal.refused : signal.waiting;
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onPressed,
      label: refused
          ? strings.syncLabelRefused(count)
          : count > 0
          ? strings.syncLabel(count)
          : signal.unreachable
          ? strings.syncLabelOffline
          : strings.syncLabelStorage,
      child: TextButton(
        onPressed: onPressed,
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size.square(touchTarget)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.xs)),
          overlayColor: WidgetStatePropertyAll(colors.ink.withValues(alpha: .08)),
          shape: WidgetStateProperty.resolveWith(
            (states) => RoundedRectangleBorder(
              borderRadius: Radii.panel,
              side: states.contains(WidgetState.focused) ? BorderSide(color: colors.ink, width: 2) : BorderSide.none,
            ),
          ),
        ),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: Space.xs,
            children: [
              SignalIcon(
                refused || signal.storage
                    ? SignalIcons.alert
                    : signal.unreachable && !signal.syncing
                    ? SignalIcons.offline
                    : SignalIcons.sync,
                size: 19,
                color: color,
              ),
              if (count > 0)
                Text(
                  '$count',
                  style: sans(14, weight: FontWeight.w600, color: color),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
