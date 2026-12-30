import '../../../core/api/generated/odometrix_api.dart' show AnalyticsGranularity, StatsPeriod;

/// Inclusive calendar-day thresholds for adaptive chart granularity.
/// Must match backend/apps/analytics/periods.py.
const dailyMaxDays = 31;
const weeklyMaxDays = 120;
const monthlyMaxDays = 731;

/// A calendar date (YYYY-MM-DD) without time-of-day or DST drift.
class CalendarDate implements Comparable<CalendarDate> {
  const CalendarDate(this.year, this.month, this.day);

  factory CalendarDate.fromDateTime(DateTime dt) => CalendarDate(dt.year, dt.month, dt.day);

  factory CalendarDate.parse(String iso) {
    final parts = iso.split('-');
    if (parts.length != 3) throw FormatException('Invalid calendar date', iso);
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final day = int.parse(parts[2]);
    final check = DateTime.utc(year, month, day);
    if (check.year != year || check.month != month || check.day != day) {
      throw FormatException('Invalid calendar date', iso);
    }
    return CalendarDate(year, month, day);
  }

  static CalendarDate? tryParse(String? iso) {
    if (iso == null || iso.isEmpty) return null;
    try {
      return CalendarDate.parse(iso);
    } on FormatException {
      return null;
    }
  }

  final int year;
  final int month;
  final int day;

  String get iso =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  DateTime get asUtc => DateTime.utc(year, month, day);
  DateTime get asLocal => DateTime(year, month, day);

  /// 1 = Monday .. 7 = Sunday, matching DateTime.weekday.
  int get weekday => asUtc.weekday;

  CalendarDate addDays(int count) {
    final next = DateTime.utc(year, month, day + count);
    return CalendarDate(next.year, next.month, next.day);
  }

  int daysUntil(CalendarDate other) => other.asUtc.difference(asUtc).inDays;

  static int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

  @override
  int compareTo(CalendarDate other) {
    final y = year.compareTo(other.year);
    if (y != 0) return y;
    final m = month.compareTo(other.month);
    if (m != 0) return m;
    return day.compareTo(other.day);
  }

  bool operator <(CalendarDate other) => compareTo(other) < 0;
  bool operator <=(CalendarDate other) => compareTo(other) <= 0;
  bool operator >(CalendarDate other) => compareTo(other) > 0;
  bool operator >=(CalendarDate other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is CalendarDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => iso;
}

/// Inclusive calendar date range [start, end].
class DateSpan {
  const DateSpan(this.start, this.end);

  final CalendarDate start;
  final CalendarDate end;

  int get days => start.daysUntil(end) + 1;

  @override
  bool operator ==(Object other) => other is DateSpan && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '$start..$end';
}

/// The owner's chosen analytics period, persisted per account under `stats_period`.
class PeriodSelection {
  const PeriodSelection.preset(this.preset) : customStart = null, customEnd = null;

  PeriodSelection.custom(CalendarDate start, CalendarDate end)
    : preset = StatsPeriod.custom,
      customStart = start <= end ? start : end,
      customEnd = start <= end ? end : start;

  static const defaultSelection = PeriodSelection.preset(StatsPeriod.last6Months);

  final StatsPeriod preset;
  final CalendarDate? customStart;
  final CalendarDate? customEnd;

  String encode() => switch ((preset, customStart, customEnd)) {
    (StatsPeriod.custom, final s?, final e?) => 'custom:${s.iso}..${e.iso}',
    _ => preset.value,
  };

  static PeriodSelection? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    if (raw.startsWith('custom:')) {
      final parts = raw.substring('custom:'.length).split('..');
      if (parts.length != 2) return null;
      final start = CalendarDate.tryParse(parts[0]);
      final end = CalendarDate.tryParse(parts[1]);
      if (start == null || end == null || start > end) return null;
      return PeriodSelection.custom(start, end);
    }
    for (final value in StatsPeriod.values) {
      if (value != StatsPeriod.custom && value.value == raw) {
        return PeriodSelection.preset(value);
      }
    }
    return null;
  }

  /// Resolve to an inclusive [DateSpan], or null for [StatsPeriod.allTime].
  DateSpan? resolve(CalendarDate today) => resolvePeriod(preset, today, customStart: customStart, customEnd: customEnd);

  @override
  bool operator ==(Object other) =>
      other is PeriodSelection &&
      other.preset == preset &&
      other.customStart == customStart &&
      other.customEnd == customEnd;

  @override
  int get hashCode => Object.hash(preset, customStart, customEnd);
}

(int, int) _shiftMonths(int year, int month, int delta) {
  final zeroBased = (year * 12 + (month - 1)) + delta;
  final nextYear = zeroBased >= 0 ? zeroBased ~/ 12 : ((zeroBased + 1) ~/ 12) - 1;
  final nextMonth = (zeroBased - nextYear * 12) + 1;
  return (nextYear, nextMonth);
}

/// Resolve a Stats preset to an inclusive [DateSpan].
/// Returns null for [StatsPeriod.allTime], which resolves from available data bounds.
DateSpan? resolvePeriod(StatsPeriod preset, CalendarDate today, {CalendarDate? customStart, CalendarDate? customEnd}) =>
    switch (preset) {
      StatsPeriod.allTime => null,
      StatsPeriod.custom => switch ((customStart, customEnd)) {
        (final s?, final e?) when s <= e => DateSpan(s, e),
        _ => throw ArgumentError('Custom period requires start <= end.'),
      },
      StatsPeriod.thisMonth => DateSpan(CalendarDate(today.year, today.month, 1), today),
      StatsPeriod.lastMonth => () {
        final (y, m) = _shiftMonths(today.year, today.month, -1);
        return DateSpan(CalendarDate(y, m, 1), CalendarDate(y, m, CalendarDate.daysInMonth(y, m)));
      }(),
      StatsPeriod.last3Months => () {
        final (y, m) = _shiftMonths(today.year, today.month, -2);
        return DateSpan(CalendarDate(y, m, 1), today);
      }(),
      StatsPeriod.last6Months => () {
        final (y, m) = _shiftMonths(today.year, today.month, -5);
        return DateSpan(CalendarDate(y, m, 1), today);
      }(),
      StatsPeriod.last12Months => () {
        final (y, m) = _shiftMonths(today.year, today.month, -11);
        return DateSpan(CalendarDate(y, m, 1), today);
      }(),
      StatsPeriod.thisYear => DateSpan(CalendarDate(today.year, 1, 1), today),
    };

/// Pick adaptive chart bucket granularity from the inclusive number of days in [span].
AnalyticsGranularity chooseGranularity(DateSpan span) {
  final days = span.days;
  if (days <= dailyMaxDays) return AnalyticsGranularity.daily;
  if (days <= weeklyMaxDays) return AnalyticsGranularity.weekly;
  if (days <= monthlyMaxDays) return AnalyticsGranularity.monthly;
  return AnalyticsGranularity.yearly;
}

/// Partition [span] into contiguous, non-overlapping inclusive calendar buckets.
List<DateSpan> bucketsForSpan(DateSpan span, {AnalyticsGranularity? granularity}) {
  final level = granularity ?? chooseGranularity(span);
  final buckets = <DateSpan>[];
  var cursor = span.start;
  while (cursor <= span.end) {
    final CalendarDate bucketEnd;
    switch (level) {
      case AnalyticsGranularity.daily:
        bucketEnd = cursor;
      case AnalyticsGranularity.weekly:
        final candidate = cursor.addDays(DateTime.sunday - cursor.weekday);
        bucketEnd = candidate <= span.end ? candidate : span.end;
      case AnalyticsGranularity.monthly:
        final candidate = CalendarDate(cursor.year, cursor.month, CalendarDate.daysInMonth(cursor.year, cursor.month));
        bucketEnd = candidate <= span.end ? candidate : span.end;
      case AnalyticsGranularity.yearly:
        final candidate = CalendarDate(cursor.year, 12, 31);
        bucketEnd = candidate <= span.end ? candidate : span.end;
    }
    buckets.add(DateSpan(cursor, bucketEnd));
    cursor = bucketEnd.addDays(1);
  }
  return buckets;
}

/// Converts between calendar dates and UTC epoch milliseconds in a target time zone.
class PeriodCalendar {
  const PeriodCalendar.utc() : _mode = _CalendarMode.utc, _offsetMs = 0;
  const PeriodCalendar.local() : _mode = _CalendarMode.local, _offsetMs = 0;
  PeriodCalendar.offset(Duration offset) : _mode = _CalendarMode.offset, _offsetMs = offset.inMilliseconds;

  final _CalendarMode _mode;
  final int _offsetMs;

  int dayStartMs(CalendarDate day) => switch (_mode) {
    _CalendarMode.utc => DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch,
    _CalendarMode.local => DateTime(day.year, day.month, day.day).millisecondsSinceEpoch,
    _CalendarMode.offset => DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch - _offsetMs,
  };

  CalendarDate dateOfMs(int epochMs) => switch (_mode) {
    _CalendarMode.utc => CalendarDate.fromDateTime(DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true)),
    _CalendarMode.local => CalendarDate.fromDateTime(DateTime.fromMillisecondsSinceEpoch(epochMs)),
    _CalendarMode.offset => CalendarDate.fromDateTime(
      DateTime.fromMillisecondsSinceEpoch(epochMs + _offsetMs, isUtc: true),
    ),
  };
}

enum _CalendarMode { utc, local, offset }

/// Match elapsed local dates, clipping the comparison to the shorter month.
DateSpan previousElapsedMonth(CalendarDate today) {
  final last = CalendarDate(today.year, today.month, 1).addDays(-1);
  return DateSpan(
    CalendarDate(last.year, last.month, 1),
    CalendarDate(last.year, last.month, today.day.clamp(1, last.day)),
  );
}
