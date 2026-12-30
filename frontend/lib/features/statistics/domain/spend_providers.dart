import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart' show Vehicle;
import '../../../core/clock.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/sync/attachment_api.dart';
import '../../../core/sync/record_api.dart';
import '../../../core/sync/sync_engine.dart';
import '../../garage/data/garage_repository.dart';
import '../../history/domain/timeline.dart';
import '../../vehicles/domain/vehicles.dart';
import 'period_distance.dart';
import 'spend.dart';
import 'stats_period.dart';
import 'stats_providers.dart';

/// The change feed omits archived rows. Refresh them on entry and after sync,
/// even if an edit left the monthly record count unchanged.
final spendArchiveProvider = FutureProvider.autoDispose.family<bool, String>((ref, id) async {
  final account = ref.watch(accountIdProvider);
  if (account == null || ref.watch(lastSyncedProvider).value == null) return false;
  final garage = ref.watch(personalGarageProvider(account).select((g) => g.value?.id));
  if (garage == null) return false;
  final engine = SyncEngine(
    ref.watch(localStoreProvider(account)),
    ref.watch(recordApiProvider),
    ref.watch(attachmentStoreProvider(account)),
    ref.watch(attachmentApiProvider),
  );
  try {
    await engine.load(garage, id);
    return true;
  } on Object {
    return false;
  }
});

typedef SpendData = ({
  SpendReport report,
  Map<String, Vehicle> vehicles,
  String currency,
  bool partial,
  List<String> missing,
  Decimal? km,
  bool estimated,
});

final spendProvider = Provider.autoDispose((ref) => ref.watch(spendForProvider(ref.watch(statsPeriodProvider))));

final spendForProvider = Provider.autoDispose.family<SpendData, PeriodSelection>((ref, selection) {
  return spendFor(
    ref,
    selection,
    ref.watch(statsVehiclesProvider),
    ref.watch(distanceForProvider(selection)),
    incomplete: ref.watch(statsHistoryIncompleteProvider),
  );
});

// Home always includes the whole ownership history, independent of Stats filters.
final overviewProvider = Provider.autoDispose.family<({SpendData spend, PeriodDistance distance}), PeriodSelection>((
  ref,
  selection,
) {
  final vehicles = ref.watch(vehicleListProvider).value ?? const <Vehicle>[];
  final distance = distanceFor(ref, selection, vehicles);
  return (
    distance: distance,
    spend: spendFor(ref, selection, vehicles, distance, incomplete: !ref.watch(historyCompleteProvider(null))),
  );
});

SpendData spendFor(
  Ref ref,
  PeriodSelection selection,
  Iterable<Vehicle> scope,
  PeriodDistance distance, {
  required bool incomplete,
}) {
  final account = ref.watch(accountIdProvider);
  final currency = account == null ? '' : ref.watch(personalGarageProvider(account)).value?.currency ?? '';
  final vehicles = {for (final v in scope) v.id: v};
  final gaps = ref.watch(historyGapsProvider);
  final missing = <String>[];
  for (final v in vehicles.values) {
    if (v.archivedAt == null) continue;
    final refresh = ref.watch(spendArchiveProvider(v.id));
    if (refresh.value != true || gaps.any((g) => g.vehicleId == v.id)) missing.add(v.name);
  }
  final partial =
      incomplete ||
      missing.isNotEmpty ||
      !ref.watch(vehicleListProvider).hasValue ||
      ref.watch(historySummaryProvider).value == null;
  final selected = selection.resolve(CalendarDate.fromDateTime(ref.watch(clockProvider)().toLocal()));
  final records = ref.watch(timelineProvider).value ?? const <LocalRecord>[];
  final report = SpendReport(records, vehicles, currency, selected);

  final covered =
      !partial &&
      !report.otherCurrency &&
      report.span != null &&
      distance.start == report.span!.start &&
      distance.end == report.span!.end &&
      distance.vehicles.every((v) => v.coversWindow);
  return (
    report: report,
    vehicles: vehicles,
    currency: currency,
    partial: partial,
    missing: missing,
    km: covered ? distance.distanceKm : null,
    estimated: distance.estimated,
  );
}
