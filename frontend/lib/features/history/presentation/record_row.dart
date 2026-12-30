import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart'
    show DistanceProblem, Expense, FillEnum, Maintenance, MeterChange, UnitEnum;
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../attachments/domain/attachments.dart';
import '../../capture/domain/charging.dart';
import '../../capture/domain/expense.dart';
import '../../capture/domain/maintenance.dart';
import '../domain/history_filter.dart';
import '../domain/timeline.dart';
import '../domain/vehicle_distance.dart';
import 'fuel_summary.dart';

/// Marks what the server has not confirmed. Null for what it has.
Widget? syncTag(SyncStatus status, Strings strings) => switch (status) {
  SyncStatus.pending => StatusTag(strings.pending, icon: SignalIcons.clock),
  SyncStatus.failed => StatusTag(strings.notAccepted, icon: SignalIcons.alert, problem: true),
  SyncStatus.synced => null,
};

/// Shared column flex weights for the wide History table (>= 720px).
abstract final class _TableFlex {
  static const date = 16;
  static const vehicle = 13;
  static const summaryWithVehicle = 27;
  static const summarySingle = 34;
  static const measure = 15;
  static const status = 15;
  static const amount = 14;
}

/// Column header row for the wide History table layout (>= 720px).
class HistoryTableHeader extends StatelessWidget {
  const HistoryTableHeader({super.key, required this.showVehicle});
  final bool showVehicle;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final style = sans(12, weight: FontWeight.w600, height: 1.2, color: signal.muted);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: signal.well,
        border: Border(bottom: BorderSide(color: signal.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: Space.sm,
          children: [
            Expanded(
              flex: _TableFlex.date,
              child: Text(strings.historyTableDate, style: style),
            ),
            if (showVehicle)
              Expanded(
                flex: _TableFlex.vehicle,
                child: Text(strings.historyTableVehicle, style: style),
              ),
            Expanded(
              flex: showVehicle ? _TableFlex.summaryWithVehicle : _TableFlex.summarySingle,
              child: Text(strings.historyTableSummary, style: style),
            ),
            Expanded(
              flex: _TableFlex.measure,
              child: Text(strings.historyTableMeasure, style: style),
            ),
            Expanded(
              flex: _TableFlex.status,
              child: Text(strings.historyTableStatus, style: style),
            ),
            Expanded(
              flex: _TableFlex.amount,
              child: Text(strings.historyTableAmount, style: style, textAlign: TextAlign.right),
            ),
          ],
        ),
      ),
    );
  }
}

/// One entry of the timeline. Renders a compact phone row or a dense wide table row,
/// and opens the record detail sheet with its files on tap.
class RecordRow extends ConsumerWidget {
  const RecordRow(
    this.record, {
    super.key,
    required this.vehicleName,
    this.wide = false,
    this.showVehicle = false,
    this.firstInTable = false,
  });

  final LocalRecord record;
  final String? vehicleName;
  final bool wide;
  final bool showVehicle;
  final bool firstInTable;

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

  SignalIcons get _icon => record.noteJson != null
      ? SignalIcons.note
      : record.chargingJson != null
      ? SignalIcons.charging
      : record.fuelJson != null
      ? SignalIcons.fuel
      : record.expenseJson != null
      ? SignalIcons.expense
      : record.maintenanceJson == null
      ? SignalIcons.odometer
      : SignalIcons.care;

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

    if (wide) {
      return _buildTableRow(
        context: context,
        signal: signal,
        strings: strings,
        formats: formats,
        visit: visit,
        expense: expense,
        odometer: odometer,
        refused: refused,
        fileCount: files.length,
        tag: tag,
        measured: measured,
        distance: distance,
      );
    }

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
              child: Center(child: SignalIcon(_icon, size: 26, color: signal.action)),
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
                  if (record.takenTitles.isNotEmpty) Text(strings.careTakenTag, style: sans(14, color: signal.muted)),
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

  Widget _buildTableRow({
    required BuildContext context,
    required Signal signal,
    required Strings strings,
    required Formats formats,
    required Maintenance? visit,
    required Expense? expense,
    required Decimal? odometer,
    required bool refused,
    required int fileCount,
    required Widget? tag,
    required Measured? measured,
    required Decimal? distance,
  }) {
    final fuel = record.fuel;
    final session = record.session;
    final tags = recordTagsOf(record);

    final String primaryTitle;
    final List<String> subDetails = [];
    if (record.noteJson != null) {
      primaryTitle = strings.note;
    } else if (session != null) {
      primaryTitle = '${strings.charging} · ${session.location.label(strings)}';
      if (session.powerKw case final power?) {
        subDetails.add('${formats.write(Decimal.parse(power))} kW');
      }
    } else if (fuel != null) {
      primaryTitle = [strings.fuel, if (fuel.grade.isNotEmpty) fuel.grade].join(' · ');
      if (fuel.station.isNotEmpty) subDetails.add(fuel.station);
      if (fuel.fill == FillEnum.full) subDetails.add(strings.fillFull);
      if (fuel.fill == FillEnum.partial) subDetails.add(strings.fillPartial);
      if (fuel.missed) subDetails.add(strings.fuelMissed);
    } else if (expense != null) {
      primaryTitle = record.expense!.title(strings);
    } else if (visit != null) {
      primaryTitle = record.description;
      subDetails.add(visitKind(record.visit!.category, strings));
      if (record.visit!.workshop.isNotEmpty) subDetails.add(record.visit!.workshop);
    } else {
      primaryTitle = strings.odometerReading;
    }

    if (tags.isNotEmpty) {
      subDetails.add(tags.map((t) => '#$t').join(' '));
    }

    final quantityParts = <String>[];
    if (fuel?.volume case final vol?) {
      final unit = fuel!.unit == UnitEnum.litre ? 'L' : 'gal';
      quantityParts.add('${formats.write(Decimal.parse(vol))} $unit');
    }
    if (session?.energyKwh case final kwh?) {
      quantityParts.add('${formats.write(Decimal.parse(kwh))} kWh');
    }
    if (measured?.trip case final trip?) {
      quantityParts.add('+${formats.travelled(trip)}');
    }

    final String? amountText;
    final bool mutedAmount;
    if (record.totalAmount != null) {
      final parsed = Decimal.parse(record.totalAmount!);
      if (visit != null && parsed == Decimal.zero) {
        amountText = strings.visitFree;
        mutedAmount = false;
      } else {
        amountText = formats.exactMoney(parsed, record.currency);
        mutedAmount = false;
      }
    } else if (visit != null) {
      amountText = strings.visitUnknown;
      mutedAmount = true;
    } else {
      amountText = '—';
      mutedAmount = true;
    }

    final changeText = measured == null ? null : _change(measured.reading, strings, formats);
    final problemText = measured == null ? null : _problem(measured, strings);

    return MergeSemantics(
      child: TextButton(
        onPressed: () => openRecord(context, record.clientId),
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(double.infinity, touchTarget)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.md, vertical: 10)),
          overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
          shape: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? RoundedRectangleBorder(
                    borderRadius: Radii.control,
                    side: BorderSide(color: signal.ink, width: 2),
                  )
                : firstInTable
                ? const RoundedRectangleBorder()
                : LinearBorder.top(side: BorderSide(color: signal.line)),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Space.sm,
          children: [
            Expanded(
              flex: _TableFlex.date,
              child: Text(formats.moment(record.occurredAt), style: sans(13, height: 1.3, color: signal.muted)),
            ),
            if (showVehicle)
              Expanded(
                flex: _TableFlex.vehicle,
                child: Text(
                  vehicleName ?? '',
                  style: sans(14, weight: FontWeight.w600, height: 1.3, color: signal.ink),
                ),
              ),
            Expanded(
              flex: showVehicle ? _TableFlex.summaryWithVehicle : _TableFlex.summarySingle,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Space.sm,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: SignalIcon(_icon, size: 19, color: signal.action),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          primaryTitle,
                          style: sans(14, weight: FontWeight.w600, height: 1.25, color: signal.ink),
                        ),
                        if (subDetails.isNotEmpty)
                          Text(subDetails.join(' · '), style: sans(12, height: 1.3, color: signal.muted)),
                        if (record.notes.isNotEmpty)
                          Text(
                            record.notes,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: sans(13, height: 1.3, color: signal.ink),
                          ),
                        if (changeText != null) Text(changeText, style: sans(12, height: 1.3, color: signal.ink)),
                        if (distance != null)
                          Text(
                            measured!.minimum
                                ? strings.distanceThenAtLeast(formats.travelled(distance))
                                : strings.distanceThen(formats.travelled(distance)),
                            style: sans(12, height: 1.3, color: signal.ink),
                          ),
                        if (problemText != null)
                          Padding(padding: const EdgeInsets.only(top: 2), child: Caution(problemText)),
                        if (record.takenTitles.isNotEmpty)
                          Text(strings.careTakenTag, style: sans(12, color: signal.muted)),
                        if (refused) Text(_refusal(record.lastError, strings), style: sans(12, color: signal.bad)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: _TableFlex.measure,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  if (odometer != null)
                    Text(formats.odometerText(odometer), style: reading(17, height: 1.15, color: signal.ink)),
                  if (quantityParts.isNotEmpty)
                    Text(
                      quantityParts.join(' · '),
                      style: odometer == null
                          ? reading(17, height: 1.15, color: signal.ink)
                          : sans(12, height: 1.3, color: signal.muted),
                    ),
                  if (odometer == null && quantityParts.isEmpty) Text('—', style: sans(13, color: signal.muted)),
                ],
              ),
            ),
            Expanded(
              flex: _TableFlex.status,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  ?tag,
                  if (fileCount > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        SignalIcon(SignalIcons.attach, size: 14, color: signal.action),
                        Flexible(
                          child: Text(
                            strings.fileCount(fileCount),
                            style: sans(12, weight: FontWeight.w500, color: signal.muted),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Expanded(
              flex: _TableFlex.amount,
              child: Text(
                amountText,
                textAlign: TextAlign.right,
                style: mutedAmount ? sans(13, color: signal.muted) : reading(19, height: 1.15, color: signal.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
