import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_store.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/timeline.dart';
import 'record_row.dart';

/// Saved records by month, newest first, for the chosen vehicle or all of them.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final timeline = ref.watch(timelineProvider);
    final chosen = ref.watch(chosenVehicleProvider);
    final records = [...?timeline.value?.where((record) => chosen == null || record.vehicleId == chosen.id)];

    if (records.isEmpty) {
      if (!timeline.hasError && ref.watch(timelineCompleteProvider)) {
        return EmptyDestination(
          title: strings.history,
          icon: SignalIcons.history,
          heading: strings.historyEmptyTitle,
          text: strings.historyEmpty,
        );
      }
      return PageBody(children: [PageTitle(strings.history), const SizedBox(height: 20), _WhyEmpty(timeline.error)]);
    }

    final names = {
      for (final vehicle in ref.watch(vehicleListProvider).value ?? const <Vehicle>[]) vehicle.id: vehicle.name,
    };
    return PageList(
      itemCount: records.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return PageTitle(strings.history);
        final record = records[index - 1];
        final month = formats.month(record.occurredAt);
        final row = RecordRow(record, vehicleName: chosen == null ? names[record.vehicleId] : null);
        if (index > 1 && formats.month(records[index - 2].occurredAt) == month) return row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(month),
            const SizedBox(height: Space.sm),
            row,
          ],
        );
      },
    );
  }
}

/// Never claims that nothing was logged before this device could know.
class _WhyEmpty extends ConsumerWidget {
  const _WhyEmpty(this.error);
  final Object? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final account = ref.watch(accountIdProvider);
    final problem = account == null ? null : ref.watch(syncProvider(account)).problem;
    final message = switch (error) {
      StorageUnavailable() => strings.storageUnavailable,
      _? => strings.historyUnreadable,
      null => switch (problem) {
        SyncProblem.unreachable => strings.historyUnreachable,
        SyncProblem.storage => strings.historyUnreadable,
        null when ref.watch(vehicleListProvider).hasError => strings.historyUnreachable,
        null => null,
      },
    };
    return message == null
        ? Text(strings.openingRecords, style: sans(15, color: Signal.of(context).muted))
        : Notice(message, tone: NoticeTone.problem);
  }
}
