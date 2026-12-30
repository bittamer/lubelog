import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart' show immutable, setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../capture/domain/charging.dart';
import '../../capture/domain/maintenance.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import 'timeline.dart';

/// Date range presets shared with analytics drill-downs.
enum HistoryDatePreset { all, thisMonth, lastMonth, last3Months, last6Months, last12Months, thisYear, custom }

/// Active filters for the unified History timeline.
///
/// Stats and Home drill-downs can populate this state via [historyFilterProvider]
/// before navigating to `/history`.
@immutable
class HistoryFilter {
  const HistoryFilter({
    this.vehicleId,
    this.query = '',
    this.types = const {},
    this.maintenanceCategories = const {},
    this.expenseCategories = const {},
    this.tags = const {},
    this.fuelGrade,
    this.datePreset = HistoryDatePreset.all,
    this.startDate,
    this.endDate,
  });

  /// Explicit vehicle filter override (e.g. from a drill-down or for an archived vehicle).
  /// When null, History uses the active header vehicle selector (`chosenVehicleProvider`).
  final String? vehicleId;
  final String query;
  final Set<RecordType> types;
  final Set<VisitCategory> maintenanceCategories;
  final Set<ExpenseCategory> expenseCategories;
  final Set<String> tags;
  final String? fuelGrade;
  final HistoryDatePreset datePreset;

  /// Inclusive local calendar date bounds used when [datePreset] is [HistoryDatePreset.custom].
  final DateTime? startDate;
  final DateTime? endDate;

  bool get hasQuery => query.trim().isNotEmpty;

  bool get hasDateFilter =>
      datePreset != HistoryDatePreset.all &&
      (datePreset != HistoryDatePreset.custom || startDate != null || endDate != null);

  bool get hasTypeOrCategoryFilter =>
      types.isNotEmpty || maintenanceCategories.isNotEmpty || expenseCategories.isNotEmpty;

  bool get hasFuelGrade => fuelGrade != null && fuelGrade!.trim().isNotEmpty;

  /// Whether filters narrow by record content (text, type, category, tag, or fuel grade).
  bool get hasContentFilters => hasQuery || hasTypeOrCategoryFilter || tags.isNotEmpty || hasFuelGrade;

  /// Whether any non-vehicle filter is active.
  bool get isActive => hasContentFilters || hasDateFilter;

  /// Number of active facets controlled inside the filter panel (excluding the search input).
  int get activePanelFilterCount =>
      types.length +
      maintenanceCategories.length +
      expenseCategories.length +
      tags.length +
      (hasFuelGrade ? 1 : 0) +
      (hasDateFilter ? 1 : 0);

  /// Total active filter facets including search text.
  int get activeFilterCount => activePanelFilterCount + (hasQuery ? 1 : 0);

  /// Inclusive local calendar date bounds for the selected preset or custom range.
  ({DateTime? start, DateTime? end}) resolvedDateRange(DateTime now) {
    final local = now.toLocal();
    final today = DateTime(local.year, local.month, local.day);
    return switch (datePreset) {
      HistoryDatePreset.all => (start: null, end: null),
      HistoryDatePreset.thisMonth => (
        start: DateTime(local.year, local.month, 1),
        end: DateTime(local.year, local.month + 1, 0),
      ),
      HistoryDatePreset.lastMonth => (
        start: DateTime(local.year, local.month - 1, 1),
        end: DateTime(local.year, local.month, 0),
      ),
      HistoryDatePreset.last3Months => (start: DateTime(local.year, local.month - 2, 1), end: today),
      HistoryDatePreset.last6Months => (start: DateTime(local.year, local.month - 5, 1), end: today),
      HistoryDatePreset.last12Months => (start: DateTime(local.year, local.month - 11, 1), end: today),
      HistoryDatePreset.thisYear => (start: DateTime(local.year, 1, 1), end: DateTime(local.year, 12, 31)),
      HistoryDatePreset.custom => (
        start: startDate == null ? null : _dateOnly(startDate!),
        end: endDate == null ? null : _dateOnly(endDate!),
      ),
    };
  }

  /// Whether [record] passes every active filter facet.
  bool matches(
    LocalRecord record, {
    required DateTime now,
    String? effectiveVehicleId,
    Iterable<String> extraSearchTerms = const [],
  }) {
    final scopeVehicle = effectiveVehicleId ?? vehicleId;
    if (scopeVehicle != null && record.vehicleId != scopeVehicle) return false;
    if (!_matchesDate(record.occurredAt, now)) return false;
    if (!_matchesTypeAndCategory(record)) return false;
    if (!_matchesFuelGrade(record)) return false;
    if (!_matchesTags(record)) return false;
    if (!_matchesQuery(record, extraSearchTerms)) return false;
    return true;
  }

  /// Whether a `YYYY-MM` month key overlaps the active date filter.
  bool matchesMonthKey(String ym, {required DateTime now}) {
    if (!hasDateFilter) return true;
    final range = resolvedDateRange(now);
    final parts = ym.split('-');
    if (parts.length != 2) return true;
    final year = int.tryParse(parts[0]), month = int.tryParse(parts[1]);
    if (year == null || month == null) return true;
    final monthStart = DateTime(year, month, 1);
    final monthEnd = DateTime(year, month + 1, 0);
    if (range.start != null && monthEnd.isBefore(range.start!)) return false;
    if (range.end != null && monthStart.isAfter(range.end!)) return false;
    return true;
  }

  bool _matchesDate(DateTime occurredAt, DateTime now) {
    if (!hasDateFilter) return true;
    final range = resolvedDateRange(now);
    final local = occurredAt.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    if (range.start != null && day.isBefore(range.start!)) return false;
    if (range.end != null && day.isAfter(range.end!)) return false;
    return true;
  }

  bool _matchesTypeAndCategory(LocalRecord record) {
    if (!hasTypeOrCategoryFilter) return true;
    final type = RecordType.fromJson(record.recordType);
    if (type == RecordType.maintenance) {
      if (maintenanceCategories.isNotEmpty) {
        final category = record.visit?.category;
        return category != null && maintenanceCategories.contains(category);
      }
      return types.contains(RecordType.maintenance);
    }
    if (type == RecordType.expense) {
      if (expenseCategories.isNotEmpty) {
        final category = record.expense?.category;
        return category != null && expenseCategories.contains(category);
      }
      return types.contains(RecordType.expense);
    }
    return types.contains(type);
  }

  bool _matchesFuelGrade(LocalRecord record) {
    if (!hasFuelGrade) return true;
    final grade = record.fuel?.grade;
    if (grade == null || grade.isEmpty) return false;
    return grade.toLowerCase() == fuelGrade!.trim().toLowerCase();
  }

  bool _matchesTags(LocalRecord record) {
    if (tags.isEmpty) return true;
    final recordTags = recordTagsOf(record).map((tag) => tag.toLowerCase()).toSet();
    if (recordTags.isEmpty) return false;
    return tags.any((selected) => recordTags.contains(selected.toLowerCase()));
  }

  bool _matchesQuery(LocalRecord record, Iterable<String> extraSearchTerms) {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return true;
    final tokens = trimmed.split(RegExp(r'\s+')).where((token) => token.isNotEmpty);
    final haystack = searchableTextOf(record, extraTerms: extraSearchTerms);
    return tokens.every(haystack.contains);
  }

  HistoryFilter copyWith({
    String? Function()? vehicleId,
    String? query,
    Set<RecordType>? types,
    Set<VisitCategory>? maintenanceCategories,
    Set<ExpenseCategory>? expenseCategories,
    Set<String>? tags,
    String? Function()? fuelGrade,
    HistoryDatePreset? datePreset,
    DateTime? Function()? startDate,
    DateTime? Function()? endDate,
  }) => HistoryFilter(
    vehicleId: vehicleId != null ? vehicleId() : this.vehicleId,
    query: query ?? this.query,
    types: types != null ? Set.unmodifiable(types) : this.types,
    maintenanceCategories: maintenanceCategories != null
        ? Set.unmodifiable(maintenanceCategories)
        : this.maintenanceCategories,
    expenseCategories: expenseCategories != null ? Set.unmodifiable(expenseCategories) : this.expenseCategories,
    tags: tags != null ? Set.unmodifiable(tags) : this.tags,
    fuelGrade: fuelGrade != null ? fuelGrade() : this.fuelGrade,
    datePreset: datePreset ?? this.datePreset,
    startDate: startDate != null ? startDate() : this.startDate,
    endDate: endDate != null ? endDate() : this.endDate,
  );

  /// Reset all filters. Preserves [vehicleId] only when [keepVehicle] is true.
  HistoryFilter cleared({bool keepVehicle = false}) => HistoryFilter(vehicleId: keepVehicle ? vehicleId : null);

  @override
  bool operator ==(Object other) =>
      other is HistoryFilter &&
      other.vehicleId == vehicleId &&
      other.query == query &&
      setEquals(other.types, types) &&
      setEquals(other.maintenanceCategories, maintenanceCategories) &&
      setEquals(other.expenseCategories, expenseCategories) &&
      setEquals(other.tags, tags) &&
      other.fuelGrade == fuelGrade &&
      other.datePreset == datePreset &&
      other.startDate == startDate &&
      other.endDate == endDate;

  @override
  int get hashCode => Object.hash(
    vehicleId,
    query,
    Object.hashAllUnordered(types),
    Object.hashAllUnordered(maintenanceCategories),
    Object.hashAllUnordered(expenseCategories),
    Object.hashAllUnordered(tags),
    fuelGrade,
    datePreset,
    startDate,
    endDate,
  );
}

DateTime _dateOnly(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// Tags attached to a maintenance visit or note record.
List<String> recordTagsOf(LocalRecord record) {
  final visitTags = record.visit?.tags;
  final noteTags = record.note?.tags;
  if ((visitTags == null || visitTags.isEmpty) && (noteTags == null || noteTags.isEmpty)) {
    return const [];
  }
  return [
    for (final tag in [...?visitTags, ...?noteTags])
      if (tag.trim().isNotEmpty) tag.trim(),
  ];
}

/// Lowercased text searched by the History search bar.
///
/// Covers description, note, workshop, fuel station, fuel grade, expense label,
/// tags, and maintenance work item titles/notes.
String searchableTextOf(LocalRecord record, {Iterable<String> extraTerms = const []}) {
  final parts = <String>[
    if (record.description.isNotEmpty) record.description,
    if (record.notes.isNotEmpty) record.notes,
  ];
  if (record.visit case final visit?) {
    parts.add(visit.category.value);
    if (visit.workshop.isNotEmpty) parts.add(visit.workshop);
    if (visit.tags case final tags?) parts.addAll(tags);
    if (visit.items case final items?) {
      for (final item in items) {
        if (item.description.isNotEmpty) parts.add(item.description);
        for (final extra in item.additionalProperties.values) {
          if (extra is String && extra.isNotEmpty) parts.add(extra);
        }
      }
    }
  }
  if (record.fuel case final fuel?) {
    if (fuel.station.isNotEmpty) parts.add(fuel.station);
    if (fuel.grade.isNotEmpty) parts.add(fuel.grade);
  }
  if (record.expense case final expense?) {
    parts.add(expense.category.value);
    if (expense.label.isNotEmpty) parts.add(expense.label);
  }
  if (record.note case final note?) {
    if (note.tags case final tags?) parts.addAll(tags);
  }
  if (record.session case final session?) {
    parts.add(session.location.value);
  }
  for (final term in extraTerms) {
    if (term.isNotEmpty) parts.add(term);
  }
  return parts.join('\n').toLowerCase();
}

/// Filter options discovered from the records in the current vehicle scope.
@immutable
class HistoryFacets {
  const HistoryFacets({required this.tags, required this.fuelGrades});

  final List<String> tags;
  final List<String> fuelGrades;
}

/// Extract deduplicated, alphabetically sorted tags and fuel grades from [records].
HistoryFacets extractHistoryFacets(Iterable<LocalRecord> records) {
  final tagsByKey = <String, String>{};
  final gradesByKey = <String, String>{};
  for (final record in records) {
    for (final tag in recordTagsOf(record)) {
      tagsByKey.putIfAbsent(tag.toLowerCase(), () => tag);
    }
    if (record.fuel?.grade case final grade? when grade.trim().isNotEmpty) {
      final clean = grade.trim();
      gradesByKey.putIfAbsent(clean.toLowerCase(), () => clean);
    }
  }
  final tags = tagsByKey.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  final grades = gradesByKey.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return HistoryFacets(tags: tags, fuelGrades: grades);
}

/// One calendar month in the unified timeline with its recorded spending total.
@immutable
class HistoryMonth {
  const HistoryMonth({
    required this.key,
    required this.monthDate,
    required this.records,
    required this.gaps,
    required this.recordedTotal,
    required this.monetaryRecordCount,
    required this.otherCurrencyCount,
  });

  /// `YYYY-MM` in the device's local calendar.
  final String key;
  final DateTime monthDate;
  final List<LocalRecord> records;
  final List<HistoryGap> gaps;

  /// Sum of saved `totalAmount` values in the garage currency, counted once per record.
  /// Null when no matching record in this month has a saved monetary total in the garage currency.
  final Decimal? recordedTotal;
  final int monetaryRecordCount;

  /// Monetary records whose currency differs from the garage currency (never converted or relabeled).
  final int otherCurrencyCount;

  bool get isPartial => gaps.isNotEmpty;
}

/// Filter and group [records] and [gaps] by local calendar month, newest first.
///
/// Each saved `totalAmount` is counted once in the garage currency. Work item sub-amounts are
/// never added on top of a maintenance visit total, and vehicle purchases/sales are excluded.
List<HistoryMonth> groupHistoryByMonth({
  required Iterable<LocalRecord> records,
  required Iterable<HistoryGap> gaps,
  required HistoryFilter filter,
  required DateTime now,
  required String garageCurrency,
  String? effectiveVehicleId,
  Iterable<String> Function(LocalRecord record)? extraSearchTerms,
}) {
  final byMonth = <String, ({List<LocalRecord> records, List<HistoryGap> gaps})>{};
  ({List<LocalRecord> records, List<HistoryGap> gaps}) bucket(String key) =>
      byMonth[key] ??= (records: <LocalRecord>[], gaps: <HistoryGap>[]);

  for (final record in records) {
    if (!filter.matches(
      record,
      now: now,
      effectiveVehicleId: effectiveVehicleId,
      extraSearchTerms: extraSearchTerms?.call(record) ?? const [],
    )) {
      continue;
    }
    bucket(monthKey(record.occurredAt)).records.add(record);
  }

  // Only show unloaded archived gap placeholders when content filters aren't narrowing records.
  if (!filter.hasContentFilters) {
    final scopeVehicle = effectiveVehicleId ?? filter.vehicleId;
    for (final gap in gaps) {
      if (scopeVehicle != null && gap.vehicleId != scopeVehicle) continue;
      if (!filter.matchesMonthKey(gap.month, now: now)) continue;
      bucket(gap.month).gaps.add(gap);
    }
  }

  final keys = byMonth.keys.toList()..sort((a, b) => b.compareTo(a));
  return [for (final key in keys) _buildMonth(key, byMonth[key]!.records, byMonth[key]!.gaps, garageCurrency)];
}

HistoryMonth _buildMonth(String key, List<LocalRecord> records, List<HistoryGap> gaps, String garageCurrency) {
  Decimal? sum;
  var monetaryCount = 0;
  var otherCurrencyCount = 0;
  for (final record in records) {
    final raw = record.totalAmount;
    if (raw == null || raw.isEmpty) continue;
    final parsed = Decimal.tryParse(raw);
    if (parsed == null) continue;
    // Never silently convert or relabel records stored in a different currency.
    if (garageCurrency.isNotEmpty && record.currency.isNotEmpty && record.currency != garageCurrency) {
      otherCurrencyCount++;
      continue;
    }
    sum = (sum ?? Decimal.zero) + parsed;
    monetaryCount++;
  }
  return HistoryMonth(
    key: key,
    monthDate: DateTime.parse('$key-01'),
    records: List.unmodifiable(records),
    gaps: List.unmodifiable(gaps),
    recordedTotal: sum,
    monetaryRecordCount: monetaryCount,
    otherCurrencyCount: otherCurrencyCount,
  );
}

/// Shared History filter state. Kept alive across navigation so returning from a record sheet,
/// attachment viewer, or another tab restores the owner's search and filters, and so Home/Stats
/// drill-downs can pre-populate filters before navigating to `/history`.
final historyFilterProvider = NotifierProvider<HistoryFilterController, HistoryFilter>(HistoryFilterController.new);

class HistoryFilterController extends Notifier<HistoryFilter> {
  @override
  HistoryFilter build() {
    ref.watch(accountIdProvider);
    ref.listen(vehicleChoiceProvider, (previous, next) {
      if (previous != next && state.vehicleId != null) {
        state = state.copyWith(vehicleId: () => null);
      }
    });
    return const HistoryFilter();
  }

  void setQuery(String query) {
    if (state.query == query) return;
    state = state.copyWith(query: query);
  }

  void toggleType(RecordType type) {
    final nextTypes = {...state.types};
    var nextMaint = state.maintenanceCategories;
    var nextExpense = state.expenseCategories;
    if (!nextTypes.add(type)) {
      nextTypes.remove(type);
      if (type == RecordType.maintenance) nextMaint = const {};
      if (type == RecordType.expense) nextExpense = const {};
    }
    state = state.copyWith(types: nextTypes, maintenanceCategories: nextMaint, expenseCategories: nextExpense);
  }

  void toggleMaintenanceCategory(VisitCategory category) {
    final next = {...state.maintenanceCategories};
    final nextTypes = {...state.types};
    if (!next.add(category)) {
      next.remove(category);
    } else {
      nextTypes.add(RecordType.maintenance);
    }
    state = state.copyWith(types: nextTypes, maintenanceCategories: next);
  }

  void toggleExpenseCategory(ExpenseCategory category) {
    final next = {...state.expenseCategories};
    final nextTypes = {...state.types};
    if (!next.add(category)) {
      next.remove(category);
    } else {
      nextTypes.add(RecordType.expense);
    }
    state = state.copyWith(types: nextTypes, expenseCategories: next);
  }

  void toggleTag(String tag) {
    final next = {...state.tags};
    final existing = next.where((t) => t.toLowerCase() == tag.toLowerCase()).firstOrNull;
    if (existing != null) {
      next.remove(existing);
    } else {
      next.add(tag);
    }
    state = state.copyWith(tags: next);
  }

  void setFuelGrade(String? grade) {
    final clean = grade?.trim();
    final next = (clean == null || clean.isEmpty) ? null : clean;
    if (state.fuelGrade?.toLowerCase() == next?.toLowerCase()) {
      state = state.copyWith(fuelGrade: () => null);
    } else {
      state = state.copyWith(fuelGrade: () => next);
    }
  }

  void setDatePreset(HistoryDatePreset preset) {
    if (preset == HistoryDatePreset.custom) {
      state = state.copyWith(datePreset: HistoryDatePreset.custom);
    } else {
      state = state.copyWith(datePreset: preset, startDate: () => null, endDate: () => null);
    }
  }

  void setCustomDateRange({DateTime? start, DateTime? end, bool clearStart = false, bool clearEnd = false}) {
    final nextStart = clearStart ? null : (start != null ? _dateOnly(start) : state.startDate);
    final nextEnd = clearEnd ? null : (end != null ? _dateOnly(end) : state.endDate);
    final hasAny = nextStart != null || nextEnd != null;
    state = state.copyWith(
      datePreset: hasAny ? HistoryDatePreset.custom : HistoryDatePreset.all,
      startDate: () => nextStart,
      endDate: () => nextEnd,
    );
  }

  void setVehicle(String? vehicleId) {
    final active = ref.read(vehiclesProvider);
    final isActiveVehicle = vehicleId != null && active.any((v) => v.id == vehicleId);
    if (vehicleId == null || isActiveVehicle) {
      ref.read(vehicleChoiceProvider.notifier).choose(vehicleId);
      state = state.copyWith(vehicleId: () => null);
    } else {
      // Archived or not-yet-loaded vehicle override stays in HistoryFilter.
      state = state.copyWith(vehicleId: () => vehicleId);
    }
  }

  /// Programmatically replace History filters in one step (for Home and Stats drill-downs).
  void apply({
    String? vehicleId,
    bool updateVehicle = false,
    String query = '',
    Set<RecordType> types = const {},
    Set<VisitCategory> maintenanceCategories = const {},
    Set<ExpenseCategory> expenseCategories = const {},
    Set<String> tags = const {},
    String? fuelGrade,
    HistoryDatePreset? datePreset,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    String? overrideVehicle = state.vehicleId;
    if (updateVehicle) {
      final active = ref.read(vehiclesProvider);
      final isActiveVehicle = vehicleId != null && active.any((v) => v.id == vehicleId);
      if (vehicleId == null || isActiveVehicle) {
        ref.read(vehicleChoiceProvider.notifier).choose(vehicleId);
        overrideVehicle = null;
      } else {
        overrideVehicle = vehicleId;
      }
    }
    final resolvedPreset =
        datePreset ?? (startDate != null || endDate != null ? HistoryDatePreset.custom : HistoryDatePreset.all);
    final normalizedTypes = {
      ...types,
      if (maintenanceCategories.isNotEmpty) RecordType.maintenance,
      if (expenseCategories.isNotEmpty) RecordType.expense,
    };
    state = HistoryFilter(
      vehicleId: overrideVehicle,
      query: query,
      types: Set.unmodifiable(normalizedTypes),
      maintenanceCategories: Set.unmodifiable(maintenanceCategories),
      expenseCategories: Set.unmodifiable(expenseCategories),
      tags: Set.unmodifiable(tags),
      fuelGrade: (fuelGrade == null || fuelGrade.trim().isEmpty) ? null : fuelGrade.trim(),
      datePreset: resolvedPreset,
      startDate: startDate == null ? null : _dateOnly(startDate),
      endDate: endDate == null ? null : _dateOnly(endDate),
    );
  }

  /// Clear all History filters (and any archived vehicle override).
  void clear() => state = const HistoryFilter();
}

/// Preserves the History timeline scroll offset across rebuilds, sheets, and file views.
final historyScrollOffsetProvider = NotifierProvider<HistoryScrollOffset, double>(HistoryScrollOffset.new);

class HistoryScrollOffset extends Notifier<double> {
  @override
  double build() {
    ref.watch(accountIdProvider);
    return 0;
  }

  void save(double offset) {
    if (offset >= 0 && state != offset) state = offset;
  }

  void reset() => state = 0;
}
