import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/formats.dart';
import '../../history/domain/history_filter.dart';
import '../../statistics/domain/stats_period.dart';
import '../../statistics/domain/stats_providers.dart';

/// What History shows, with its dates worked out on this device's calendar.
@immutable
class HistoryExport {
  HistoryExport(HistoryFilter filter, {required String? vehicleId, required DateTime now})
    : this._(filter, vehicleId, filter.resolvedDateRange(now));

  HistoryExport._(this.filter, this.vehicleId, ({DateTime? start, DateTime? end}) range)
    : start = range.start == null ? null : isoDay(range.start!),
      end = range.end == null ? null : isoDay(range.end!);

  final HistoryFilter filter;

  /// Null for the whole garage. The filter names a vehicle only when it differs from the selector.
  final String? vehicleId;

  /// Inclusive days as the API writes them.
  final String? start, end;
}

/// What one tab of Stats shows.
typedef StatsExport = ({StatsTab tab, String? vehicleId, bool activeOnly, DateSpan? span, String task});

/// The filters of the page that opened the sheet, for a vehicle's own History. They live in that page
/// and not in [historyFilterProvider]. Gone after a reload, as the page's filters are too.
final pageFilterProvider = NotifierProvider<PageFilter, HistoryFilter>(PageFilter.new);

class PageFilter extends Notifier<HistoryFilter> {
  @override
  HistoryFilter build() => const HistoryFilter();
  void hold(HistoryFilter filter) => state = filter;
}

/// A name that says what is inside, such as odometrix-costs-avanza-2026-07-01-2026-12-30.csv.
String exportName(String content, {String? vehicle, String? start, String? end}) {
  final name = vehicle?.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-');
  final short = name == null ? null : String.fromCharCodes(name.runes.take(40)).replaceAll(RegExp(r'^-+|-+$'), '');
  final parts = [
    'odometrix',
    content,
    if (short != null && short.isNotEmpty) short,
    if (start != null) start else if (end != null) 'until',
    ?end,
  ];
  return '${parts.join('-')}.csv';
}
