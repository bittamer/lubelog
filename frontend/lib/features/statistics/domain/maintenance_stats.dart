import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart' show Vehicle;
import '../../../core/clock.dart';
import '../../../core/storage/local_database.dart';
import '../../capture/domain/maintenance.dart';
import '../../history/domain/timeline.dart';
import '../../history/domain/vehicle_distance.dart';
import 'stats_period.dart';
import 'stats_providers.dart';

typedef ServiceInterval = ({LocalRecord record, int? days, Decimal? km});
typedef ServiceSummary = ({
  Vehicle vehicle,
  InvoiceTotals totals,
  CalendarDate last,
  CalendarDate asOf,
  int days,
  Decimal? km,
  CalendarDate? through,
});
typedef ServiceBucket = ({DateSpan span, InvoiceTotals totals});

class InvoiceTotals {
  InvoiceTotals(Iterable<ServiceInterval> visits) {
    for (final visit in visits) {
      count++;
      final amount = visit.record.totalAmount;
      if (amount == null) {
        unknown++;
      } else {
        currency = visit.record.currency;
        total = (total ?? Decimal.zero) + Decimal.parse(amount);
      }
    }
  }
  int count = 0, unknown = 0;
  String currency = '';
  Decimal? total;
}

class MaintenanceStats {
  final tasks = <String, String>{};
  final history = <ServiceInterval>[];
  final vehicles = <ServiceSummary>[];
  final buckets = <ServiceBucket>[];
  late final totals = InvoiceTotals(history);
}

/// The task chosen in Stats, in lower case. Empty for all. It lasts as long as the tab is open.
final maintenanceTaskProvider = NotifierProvider.autoDispose<MaintenanceTask, String>(MaintenanceTask.new);

class MaintenanceTask extends Notifier<String> {
  @override
  String build() => '';
  void choose(String task) => state = task;
}

/// The bar that narrows both the list of visits and the export sheet.
final maintenanceBarProvider = NotifierProvider.autoDispose<MaintenanceBar, DateSpan?>(MaintenanceBar.new);

class MaintenanceBar extends Notifier<DateSpan?> {
  @override
  DateSpan? build() {
    ref.watch(maintenanceTaskProvider);
    ref.watch(statsPeriodProvider);
    return null;
  }

  void toggle(DateSpan span) => state = state == span ? null : span;
  void clear() => state = null;
}

final selectedServiceBucketProvider = Provider.autoDispose<ServiceBucket?>((ref) {
  final chosen = ref.watch(maintenanceBarProvider);
  if (chosen == null) return null;
  final stats = ref.watch(maintenanceStatsProvider(ref.watch(maintenanceTaskProvider)));
  return stats.buckets.where((b) => b.span == chosen).firstOrNull;
});

final maintenanceStatsProvider = Provider.autoDispose.family<MaintenanceStats, String>((ref, task) {
  final today = CalendarDate.fromDateTime(ref.watch(clockProvider)().toLocal());
  final span = ref.watch(statsPeriodProvider).resolve(today);
  return maintenanceStats(
    ref.watch(statsVehiclesProvider),
    ref.watch(timelineProvider).value ?? const [],
    span,
    today,
    task,
  );
});

CalendarDate _day(DateTime at) => CalendarDate.fromDateTime(at.toLocal());

/// Resolve task intervals before clipping to the requested start. Only the visit ending an
/// interval contributes its invoice. A missing visit reading never borrows a nearby reading.
MaintenanceStats maintenanceStats(
  List<Vehicle> vehicles,
  List<LocalRecord> records,
  DateSpan? span,
  CalendarDate today,
  String task,
) {
  final result = MaintenanceStats();
  final end = span != null && span.end < today ? span.end : today;
  final grouped = {for (final v in vehicles) v.id: <LocalRecord>[]};
  for (final r in records) {
    if (r.syncStatus != SyncStatus.failed && (r.maintenanceJson != null || r.enteredValue != null)) {
      grouped[r.vehicleId]?.add(r);
    }
  }
  int chronological(LocalRecord a, LocalRecord b) {
    final order = a.occurredAt.compareTo(b.occurredAt);
    return order != 0 ? order : a.clientId.compareTo(b.clientId);
  }

  for (final v in vehicles) {
    final start = CalendarDate.tryParse(v.purchasedAt);
    final sold = CalendarDate.tryParse(v.soldAt);
    final archived = v.archivedAt;
    final stop = sold ?? (archived == null ? null : _day(archived));
    final until = stop != null && stop < end ? stop : end;
    final rows = grouped[v.id]!
      ..removeWhere((r) {
        final day = _day(r.occurredAt);
        return day > until ||
            start != null && day < start ||
            sold == null && archived != null && !r.occurredAt.isBefore(archived);
      })
      ..sort(chronological);
    final positions = <String, ({int segment, Decimal km, CalendarDate date})>{};
    var segment = 0;
    for (final point in VehicleDistance.measure([for (final row in rows) ?row.observation]).readings) {
      if (!point.counted) continue;
      if (point.trip == null) segment++;
      positions[point.reading.id] = (segment: segment, km: point.distance!, date: _day(point.reading.at));
    }
    Decimal? distance(String from, String to) {
      final a = positions[from], b = positions[to];
      if (a == null || b == null || a.segment != b.segment || b.km < a.km) return null;
      return b.km - a.km;
    }

    LocalRecord? previous;
    final selected = <ServiceInterval>[];
    for (final row in rows) {
      final detail = row.visit;
      if (detail == null) continue;
      final labels = [row.description, ...?detail.tags, ...?detail.items?.map((item) => item.description)];
      final names = {
        for (final label in labels)
          if (label.trim().isNotEmpty) label.trim().toLowerCase(): label.trim(),
      };
      result.tasks.addAll(names);
      if (task.isNotEmpty && !names.containsKey(task)) continue;
      final day = _day(row.occurredAt);
      if (span == null || day >= span.start) {
        selected.add((
          record: row,
          days: previous == null ? null : _day(previous.occurredAt).daysUntil(day),
          km: previous == null ? null : distance(previous.clientId, row.clientId),
        ));
      }
      previous = row;
    }
    if (selected.isEmpty) continue;
    result.history.addAll(selected);
    final last = selected.last.record;
    final latest = positions.keys.lastOrNull;
    final km = latest == null || latest == last.clientId ? null : distance(last.clientId, latest);
    result.vehicles.add((
      vehicle: v,
      totals: InvoiceTotals(selected),
      last: _day(last.occurredAt),
      asOf: until,
      days: _day(last.occurredAt).daysUntil(until),
      km: km,
      through: km == null ? null : positions[latest]!.date,
    ));
  }
  final history = result.history..sort((a, b) => chronological(a.record, b.record));
  if (history.isEmpty) return result;
  final range = span ?? DateSpan(_day(history.first.record.occurredAt), _day(history.last.record.occurredAt));
  var index = 0;
  for (final bucket in bucketsForSpan(range)) {
    final start = index;
    while (index < history.length && _day(history[index].record.occurredAt) <= bucket.end) {
      index++;
    }
    result.buckets.add((span: bucket, totals: InvoiceTotals(history.getRange(start, index))));
  }
  return result;
}
