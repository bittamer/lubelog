import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/storage/local_store.dart';
import '../../attachments/presentation/attached_files.dart';
import '../../capture/domain/expense.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../capture/domain/maintenance.dart';
import '../../capture/domain/charging.dart';
import 'fuel_summary.dart';
import '../domain/related_record.dart';
import '../domain/timeline.dart';

/// One record and the files kept with it.
class RecordSheet extends ConsumerWidget {
  const RecordSheet({super.key, required this.state});
  final GoRouterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final formats = ref.watch(formatsProvider);
    final timeline = ref.watch(timelineProvider);
    final id = state.uri.queryParameters['record'];
    final record = timeline.value?.where((record) => record.clientId == id).firstOrNull;
    final vehicle = ref
        .watch(vehicleListProvider)
        .value
        ?.where((Vehicle vehicle) => vehicle.id == record?.vehicleId)
        .firstOrNull;
    final visit = record?.visit;
    return SheetFrame(
      state: state,
      title: (strings) => record?.noteJson != null
          ? strings.note
          : record?.chargingJson != null
          ? strings.charging
          : record?.fuelJson != null
          ? strings.fuel
          : visit == null
          ? record?.expense?.title(strings) ?? strings.odometerReading
          : visitKind(visit.category, strings),
      builder: (context, strings, close) {
        if (record == null) {
          return [
            timeline.isLoading
                ? Text(strings.openingRecords, style: sans(15, color: signal.muted))
                : Notice(strings.recordGone, tone: NoticeTone.information),
          ];
        }
        final odometer = record.odometer(formats);
        final note = record.note;
        final related = note?.relatedId == null
            ? null
            : timeline.value
                  ?.where(
                    (row) =>
                        row.garageId == record.garageId &&
                        row.vehicleId == record.vehicleId &&
                        row.serverId == note!.relatedId,
                  )
                  .firstOrNull;
        return [
          if (record.chargingJson != null)
            Text(record.sessionSummary(strings, formats, detailed: true), style: sans(16, color: signal.ink)),
          if (record.fuel case final fuel?)
            Text(fuelSummary(record, fuel, strings, formats, detailed: true), style: sans(17, color: signal.ink)),
          if (visit != null) ...[
            Text(record.description, style: sans(20, color: signal.ink)),
            Text(record.visitPrice(strings, formats), style: reading(26, color: signal.ink)),
            if (visit.workshop.isNotEmpty) Text(visit.workshop, style: sans(16, color: signal.ink)),
            for (final item in visit.items ?? const <WorkItem>[])
              Text(
                [
                  item.description,
                  if (item.amount != null) visitMoney(Decimal.parse(item.amount!), record.currency, formats),
                ].join(' · '),
                style: sans(15, color: signal.ink),
              ),
            if (visit.tags?.isNotEmpty ?? false) Text(visit.tags!.join(', '), style: sans(14, color: signal.muted)),
          ],
          if (record.expense != null) Text(record.paid(formats), style: reading(30, color: signal.ink)),
          if (odometer != null) Text(formats.odometerText(odometer), style: reading(30, color: signal.ink)),
          Text([?vehicle?.name, formats.moment(record.occurredAt)].join(' · '), style: sans(13, color: signal.muted)),
          if (record.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(record.notes, style: sans(15, color: signal.ink)),
            ),
          if (note?.tags?.isNotEmpty ?? false) Text(note!.tags!.join(', '), style: sans(14, color: signal.muted)),
          if (note?.relatedId != null) ...[
            const SizedBox(height: Space.sm),
            Text(strings.relatedRecord, style: sans(15, color: signal.ink)),
            if (related == null)
              Text(strings.recordGone, style: sans(14, color: signal.muted))
            else
              TextButton(
                onPressed: () => openRecord(context, related.clientId),
                child: Text(relatedLabel(related, strings, formats)),
              ),
          ],
          const SizedBox(height: 18),
          Semantics(
            header: true,
            child: Text(
              strings.files,
              style: sans(15, weight: FontWeight.w500, color: signal.ink),
            ),
          ),
          const SizedBox(height: Space.sm),
          AttachedFiles(
            key: ValueKey(record.clientId),
            owner: (garageId: record.garageId, vehicleId: record.vehicleId, recordClientId: record.clientId),
            location: Routes.record(record.clientId),
            canAdd: vehicle != null && vehicle.archivedAt == null,
          ),
        ];
      },
    );
  }
}
