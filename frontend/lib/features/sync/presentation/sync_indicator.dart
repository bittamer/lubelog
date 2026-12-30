import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_store.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/conflicts.dart';
import '../domain/sync_controller.dart';

/// What the header has to say about sync.
typedef SyncSignal = ({
  int waiting,
  int refused,
  int attention,
  bool unreachable,
  bool storage,
  bool version,
  bool syncing,
});

/// Records and files the server has not confirmed.
final syncCountsProvider = StreamProvider.autoDispose<SyncCounts>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return const Stream.empty();
  return ref.watch(localStoreProvider(account)).watchSyncCounts();
});

const noCounts = (waiting: 0, refused: 0, files: 0, cached: 0);

/// Null while there is nothing to say. That includes a record on its way out for the first time, so
/// an ordinary save online shows nothing.
final syncSignalProvider = Provider.autoDispose<SyncSignal?>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return null;
  final state = ref.watch(syncProvider(account));
  final counts = ref.watch(syncCountsProvider).value ?? noCounts;
  final summary = ref.watch(attentionProvider);
  final attention = summary.total > counts.refused ? summary.total : counts.refused;
  final late = counts.waiting > 0 && !state.syncing;
  if (state.problem == null && attention == 0 && !late && !state.slow) return null;
  return (
    waiting: counts.waiting,
    refused: counts.refused,
    attention: attention,
    unreachable: state.problem == SyncProblem.unreachable,
    storage: state.problem == SyncProblem.storage,
    version: state.problem == SyncProblem.version,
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
    final attention = signal.attention > 0;
    final color = refused
        ? colors.bad
        : attention
        ? colors.warn
        : colors.muted;
    final count = attention ? signal.attention : signal.waiting;
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onPressed,
      label: refused && signal.attention == signal.refused
          ? strings.syncLabelRefused(signal.refused)
          : attention
          ? strings.syncLabelAttention(signal.attention)
          : count > 0
          ? strings.syncLabel(count)
          : signal.unreachable
          ? strings.syncLabelOffline
          : signal.storage
          ? strings.syncLabelStorage
          : signal.version
          ? strings.syncLabelVersion
          : strings.syncing,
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
                attention || signal.storage || signal.version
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
