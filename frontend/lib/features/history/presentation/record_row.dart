import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../attachments/domain/attachments.dart';
import '../domain/timeline.dart';

/// Marks what the server has not confirmed. Null for what it has.
Widget? syncTag(SyncStatus status, Strings strings) => switch (status) {
  SyncStatus.pending => StatusTag(strings.pending, icon: SignalIcons.clock),
  SyncStatus.failed => StatusTag(strings.notAccepted, icon: SignalIcons.alert, problem: true),
  SyncStatus.synced => null,
};

/// One entry of the timeline. It opens the record with its files.
class RecordRow extends ConsumerWidget {
  const RecordRow(this.record, {super.key, required this.vehicleName});
  final LocalRecord record;
  final String? vehicleName;

  static String _refusal(String? code, Strings strings) => switch (code) {
    'vehicle_archived' => strings.refusedArchived,
    'permission_denied' => strings.refusedAccess,
    'conflict' => strings.refusedConflict,
    _ => strings.refusedOther,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final odometer = record.odometer(formats);
    final refused = record.syncStatus == SyncStatus.failed;
    final files = ref.watch(
      filesOfProvider((garageId: record.garageId, vehicleId: record.vehicleId, recordClientId: record.clientId)),
    );
    // The record comes first. Once it is safe, its files may still be waiting.
    final tag = syncTag(record.syncStatus == SyncStatus.synced ? worstOf(files) : record.syncStatus, strings);
    // A refusal explains itself, which takes the whole width.
    final below = refused || MediaQuery.sizeOf(context).width < 340 * MediaQuery.textScalerOf(context).scale(1);
    return MergeSemantics(
      child: TextButton(
        onPressed: () => openRecord(context, record.clientId),
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(double.infinity, touchTarget)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 9)),
          overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
          shape: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? RoundedRectangleBorder(
                    borderRadius: Radii.control,
                    side: BorderSide(color: signal.ink, width: 2),
                  )
                : LinearBorder.top(side: BorderSide(color: signal.line)),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: Center(child: SignalIcon(SignalIcons.odometer, size: 26, color: signal.action)),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    odometer == null ? strings.odometerReading : formats.odometerText(odometer),
                    style: reading(22, height: 1.15, color: signal.ink),
                  ),
                  Text(
                    [?vehicleName, formats.moment(record.occurredAt)].join(' · '),
                    style: sans(13, color: signal.muted),
                  ),
                  if (record.notes.isNotEmpty) Text(record.notes, style: sans(14, color: signal.ink)),
                  if (files.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          SignalIcon(SignalIcons.attach, size: 15, color: signal.action),
                          Flexible(
                            child: Text(
                              strings.fileCount(files.length),
                              style: sans(13, weight: FontWeight.w500, color: signal.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (refused) Text(_refusal(record.lastError, strings), style: sans(14, color: signal.bad)),
                  if (below && tag != null) Padding(padding: const EdgeInsets.only(top: 5), child: tag),
                ],
              ),
            ),
            if (!below && tag != null) ...[const SizedBox(width: Space.md), tag],
          ],
        ),
      ),
    );
  }
}
