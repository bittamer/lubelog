import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart' show DistanceProblem, MeterChange;
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../attachments/domain/attachments.dart';
import '../../capture/domain/maintenance.dart';
import '../../capture/domain/expense.dart';
import '../../capture/domain/charging.dart';
import 'fuel_summary.dart';
import '../domain/timeline.dart';
import '../domain/vehicle_distance.dart';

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
    'currency_mismatch' => strings.expenseCurrencyChanged,
    'conflict' => strings.refusedConflict,
    _ => strings.refusedOther,
  };

  static String? _change(Observation reading, Strings strings, Formats formats) =>
      switch ((reading.change, reading.endKm)) {
        (MeterChange.none, _) => null,
        (MeterChange.rollover, final end) => strings.rolledOverAt(formats.travelled(end!)),
        (MeterChange.replacement, final end?) => strings.replacedAt(formats.travelled(end)),
        (MeterChange.replacement, null) => strings.replaced,
      };

  static String? _problem(Measured row, Strings strings) => switch (row.problem) {
    DistanceProblem.none => null,
    DistanceProblem.outOfLine => strings.problemOutOfLine,
    DistanceProblem.unexplainedDrop =>
      row.reading.change == MeterChange.none ? strings.problemDrop : strings.problemChange,
    DistanceProblem.endUnknown => strings.problemEnd,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final visit = record.visit;
    final expense = record.expense;
    final odometer = record.odometer(formats);
    final refused = record.syncStatus == SyncStatus.failed;
    final files = ref.watch(
      filesOfProvider((garageId: record.garageId, vehicleId: record.vehicleId, recordClientId: record.clientId)),
    );
    // The record comes first. Once it is safe, its files may still be waiting.
    final tag = syncTag(record.syncStatus == SyncStatus.synced ? worstOf(files) : record.syncStatus, strings);
    final measured = ref.watch(vehicleDistanceProvider(record.vehicleId)).of(record.clientId);
    // Until the odometer changes, it already shows the vehicle's distance.
    final distance = measured != null && measured.restarted ? measured.distance : null;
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
              child: Center(
                child: SignalIcon(
                  record.noteJson != null
                      ? SignalIcons.note
                      : record.chargingJson != null
                      ? SignalIcons.charging
                      : record.fuelJson != null
                      ? SignalIcons.fuel
                      : expense != null
                      ? SignalIcons.expense
                      : visit == null
                      ? SignalIcons.odometer
                      : SignalIcons.care,
                  size: 26,
                  color: signal.action,
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (expense != null)
                    Text(
                      expense.title(strings),
                      style: sans(16, weight: FontWeight.w600, color: signal.ink),
                    ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 9,
                    children: [
                      if (record.noteJson != null) ...[
                        Text(strings.note, style: reading(22, height: 1.15, color: signal.ink)),
                        if (odometer != null)
                          Text(formats.odometerText(odometer), style: sans(14, color: signal.muted)),
                      ] else if (record.chargingJson != null) ...[
                        Text(
                          '${strings.charging} · ${record.sessionSummary(strings, formats)}',
                          style: reading(22, height: 1.15, color: signal.ink),
                        ),
                        if (odometer != null)
                          Text(formats.odometerText(odometer), style: sans(14, color: signal.muted)),
                      ] else if (record.fuel case final fuel?) ...[
                        Text(
                          '${strings.fuel} · ${fuelSummary(record, fuel, strings, formats)}',
                          style: reading(22, height: 1.15, color: signal.ink),
                        ),
                        if (odometer != null)
                          Text(formats.odometerText(odometer), style: sans(14, color: signal.muted)),
                      ] else if (expense != null) ...[
                        Text(record.paid(formats), style: reading(22, height: 1.15, color: signal.ink)),
                        if (odometer != null)
                          Text(formats.odometerText(odometer), style: reading(22, height: 1.15, color: signal.ink)),
                      ] else ...[
                        Text(
                          visit != null
                              ? record.description
                              : odometer == null
                              ? strings.odometerReading
                              : formats.odometerText(odometer),
                          style: reading(22, height: 1.15, color: signal.ink),
                        ),
                        if (visit != null) ...[
                          Text(record.visitPrice(strings, formats), style: sans(15, color: signal.ink)),
                          if (odometer != null)
                            Text(formats.odometerText(odometer), style: sans(14, color: signal.muted)),
                        ],
                      ],
                      if (measured?.trip case final trip?)
                        Text('+${formats.travelled(trip)}', style: sans(14, color: signal.muted)),
                    ],
                  ),
                  Text(
                    [?vehicleName, formats.moment(record.occurredAt)].join(' · '),
                    style: sans(13, color: signal.muted),
                  ),
                  if (measured != null)
                    if (_change(measured.reading, strings, formats) case final change?)
                      Text(change, style: sans(14, color: signal.ink)),
                  if (distance != null)
                    Text(
                      measured!.minimum
                          ? strings.distanceThenAtLeast(formats.travelled(distance))
                          : strings.distanceThen(formats.travelled(distance)),
                      style: sans(14, color: signal.ink),
                    ),
                  if (measured != null)
                    if (_problem(measured, strings) case final problem?)
                      Padding(padding: const EdgeInsets.only(top: 3), child: Caution(problem)),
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
