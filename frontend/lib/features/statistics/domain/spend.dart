import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart' show Vehicle, ExpenseCategory;
import '../../../core/l10n/formats.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import 'stats_period.dart';

/// Missing amounts do not establish a zero. Each tier includes the previous one.
class RecordedCosts {
  Decimal? energy, running, total;
  List<Decimal?> get values => [energy, running, total];

  void add(String kind, String? raw) {
    if (raw == null || !const {'fuel', 'charging', 'maintenance', 'expense'}.contains(kind)) return;
    final amount = Decimal.parse(raw);
    total = (total ?? Decimal.zero) + amount;
    if (kind == 'expense') return;
    running = (running ?? Decimal.zero) + amount;
    if (kind == 'maintenance') return;
    energy = (energy ?? Decimal.zero) + amount;
  }

  List<String?> rates(Formats formats, String currency, Decimal? km, {required bool covered}) => [
    for (final value in values)
      covered && value != null && km != null ? formats.costPerDistance(value, currency, km) : null,
  ];
}

class SpendGroup {
  final records = <LocalRecord>[];
  Decimal amount = Decimal.zero;
  void add(LocalRecord record) {
    records.add(record);
    amount += Decimal.parse(record.totalAmount!);
  }
}

typedef SpendCategory = ({String kind, ExpenseCategory? expense});

class SpendReport {
  final costs = RecordedCosts();
  final vehicles = <String, SpendGroup>{};
  final categories = <SpendCategory, SpendGroup>{};
  final periods = <DateSpan, SpendGroup>{};
  bool otherCurrency = false;
  bool pending = false;
  DateSpan? span;

  SpendReport(Iterable<LocalRecord> records, Map<String, Vehicle> scope, String currency, DateSpan? selected) {
    final payments = <LocalRecord>[];
    for (final r in records) {
      final vehicle = scope[r.vehicleId];
      if (vehicle == null || r.syncStatus == SyncStatus.failed || r.totalAmount == null) continue;
      final day = CalendarDate.fromDateTime(r.occurredAt.toLocal());
      if (selected != null && (day < selected.start || day > selected.end)) continue;
      if (vehicle.purchasedAt != null && day < CalendarDate.parse(vehicle.purchasedAt!)) continue;
      if (vehicle.soldAt != null
          ? day > CalendarDate.parse(vehicle.soldAt!)
          : vehicle.archivedAt != null && r.occurredAt.isAfter(vehicle.archivedAt!)) {
        continue;
      }
      if (r.currency != currency) {
        otherCurrency = true;
        continue;
      }
      if (!const {'fuel', 'charging', 'maintenance', 'expense'}.contains(r.recordType)) continue;
      pending |= r.syncStatus == SyncStatus.pending;
      costs.add(r.recordType, r.totalAmount);
      vehicles.putIfAbsent(r.vehicleId, SpendGroup.new).add(r);
      categories.putIfAbsent((kind: r.recordType, expense: r.expense?.category), SpendGroup.new).add(r);
      payments.add(r);
    }
    span = selected;
    if (payments.isEmpty) return;
    // The timeline is newest first. All time includes costs beyond the meter history.
    CalendarDate date(LocalRecord r) => CalendarDate.fromDateTime(r.occurredAt.toLocal());
    final range = selected ?? DateSpan(date(payments.last), date(payments.first));
    span = range;
    final buckets = bucketsForSpan(range);
    var index = buckets.length - 1;
    for (final r in payments) {
      final day = date(r);
      while (index > 0 && day < buckets[index].start) {
        index--;
      }
      periods.putIfAbsent(buckets[index], SpendGroup.new).add(r);
    }
  }
}
