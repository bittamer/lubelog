import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../attachments/presentation/attached_files.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../capture/domain/charging.dart';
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
    return SheetFrame(
      state: state,
      title: (strings) => record?.chargingJson != null ? strings.charging : strings.odometerReading,
      builder: (context, strings, close) {
        if (record == null) {
          return [
            timeline.isLoading
                ? Text(strings.openingRecords, style: sans(15, color: signal.muted))
                : Notice(strings.recordGone, tone: NoticeTone.information),
          ];
        }
        final odometer = record.odometer(formats);
        return [
          if (record.chargingJson != null)
            Text(record.sessionSummary(strings, formats, detailed: true), style: sans(16, color: signal.ink)),
          if (odometer != null) Text(formats.odometerText(odometer), style: reading(30, color: signal.ink)),
          Text([?vehicle?.name, formats.moment(record.occurredAt)].join(' · '), style: sans(13, color: signal.muted)),
          if (record.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(record.notes, style: sans(15, color: signal.ink)),
            ),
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
