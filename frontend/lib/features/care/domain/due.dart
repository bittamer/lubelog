import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart' show DistanceProblem, Reminder;
import '../../../core/l10n/units.dart';
import '../../history/domain/vehicle_distance.dart';
import '../../statistics/domain/stats_period.dart' show CalendarDate;
import 'recurrence.dart';

/// Where work stands, the least urgent first.
enum DueStatus { planned, onTrack, dueSoon, due, overdue }

/// How far away a date and a distance are, and what that makes the work. The most urgent one counts.
///
/// The server computes the same in backend/apps/care/due.py. Both have to agree with
/// fixtures/calculations/reminder_due.json. Pausing and snoozing never change a status.
class Due {
  const Due._(
    this.status, {
    this.days,
    this.km,
    this.dateCounts = false,
    this.distanceCounts = false,
    this.atMost = false,
    this.readingDays,
    this.stale = false,
  });

  factory Due.of(
    Reminder reminder, {
    required DateTime today,
    required VehicleDistance distance,
    int staleAfter = staleAfterDays,
  }) => Due.measure(
    date: reminder.dueDate,
    mark: Mark.saved(reminder.dueOdometer),
    rule: Rule.saved(reminder.repeat),
    warnDays: reminder.warnDays,
    warnKm: ownWarnKm(reminder),
    today: today,
    distance: distance,
    staleAfter: staleAfter,
  );

  factory Due.measure({
    String? date,
    Mark? mark,
    Rule? rule,
    int? warnDays,
    Decimal? warnKm,
    required DateTime today,
    required VehicleDistance distance,
    int staleAfter = staleAfterDays,
  }) {
    if (date == null && mark == null && rule == null) return const Due._(DueStatus.planned);
    final now = CalendarDate.fromDateTime(today);
    final days = date == null ? null : now.daysUntil(CalendarDate.parse(date));
    final (km, atMost, readAt) = mark == null ? (null, false, null) : _left(mark, distance);
    final readingDays = readAt == null ? null : CalendarDate.fromDateTime(readAt.toLocal()).daysUntil(now);
    final byDate = days == null ? null : _status(days.compareTo(0), soon: days <= (warnDays ?? soonDays(rule)));
    final byDistance = km == null ? null : _status(km.compareTo(Decimal.zero), soon: km <= (warnKm ?? soonKm(rule)));
    // Without a reading nobody knows how far it is, so distance alone raises no alarm.
    final status = [?byDate, ?byDistance, DueStatus.onTrack].reduce((a, b) => a.index >= b.index ? a : b);
    return Due._(
      status,
      days: days,
      km: km,
      dateCounts: byDate == status,
      distanceCounts: byDistance == status,
      atMost: atMost,
      readingDays: readingDays,
      stale: readingDays != null && readingDays > staleAfter,
    );
  }

  /// How old the last reading may be unless its owner chose otherwise.
  static const staleAfterDays = 30;

  /// The distance ahead its owner chose for the warning, in kilometres to a tenth.
  static Decimal? ownWarnKm(Reminder reminder) => switch (reminder.warnDistance) {
    final ahead? =>
      DistanceUnit.values.byName(ahead.enteredUnit.value).toKm(Decimal.parse(ahead.enteredValue)).round(scale: 1),
    null => null,
  };

  /// How many days ahead work is due soon unless its owner chose otherwise: a tenth of the interval
  /// up to 30, or seven for one-off work.
  static int soonDays(Rule? rule) => switch (rule?.nominalDays) {
    final interval? => interval ~/ 10 < 30 ? interval ~/ 10 : 30,
    null => 7,
  };

  /// The same in kilometres: a tenth of the interval up to 500, or 100 for one-off work.
  static Decimal soonKm(Rule? rule) {
    final interval = rule?.distanceKm;
    if (interval == null) return Decimal.fromInt(100);
    final tenth = interval.shift(-1).round(scale: 1), most = Decimal.fromInt(500);
    return tenth < most ? tenth : most;
  }

  final DueStatus status;

  /// Calendar days until the date, and kilometres until the odometer shows the number, to a tenth.
  /// Negative once past. Null without that threshold, or without a reading to measure from.
  final int? days;
  final Decimal? km;

  /// Which of the two gives [status].
  final bool dateCounts, distanceCounts;

  /// Whether part of the distance since is unknown, so that less than [km] may be left.
  final bool atMost;

  /// How old the reading behind [km] is, and whether that is too old to rely on. The date never
  /// depends on it.
  final int? readingDays;
  final bool stale;

  static DueStatus _status(int sign, {required bool soon}) => switch (sign) {
    < 0 => DueStatus.overdue,
    0 => DueStatus.due,
    _ => soon ? DueStatus.dueSoon : DueStatus.onTrack,
  };

  /// How far [mark] still was at one reading. Null when that reading is not counted.
  static Decimal? leftAt(Mark mark, VehicleDistance distance, String readingId) {
    final now = distance.of(readingId);
    if (now == null || !now.counted) return null;
    final counted = distance.readings.where((row) => row.counted);
    final base = counted.lastWhere((row) => !row.reading.at.isAfter(mark.at), orElse: () => counted.first);
    return (base.distance! + mark.unit.toKm(mark.value) - base.reading.km - now.distance!).round(scale: 1);
  }

  /// The number belongs to the odometer the vehicle had at that moment. Measuring by vehicle
  /// distance from there keeps it right after a replacement or a rollover.
  static (Decimal?, bool, DateTime?) _left(Mark mark, VehicleDistance distance) {
    final counted = [...distance.readings.where((row) => row.counted)];
    if (counted.isEmpty) return (null, false, null);
    final before = counted.lastIndexWhere((row) => !row.reading.at.isAfter(mark.at));
    final from = before < 0 ? 0 : before, base = counted[from], now = counted.last;
    final left = base.distance! + mark.unit.toKm(mark.value) - base.reading.km - now.distance!;
    return (
      left.round(scale: 1),
      counted.skip(from + 1).any((row) => row.problem != DistanceProblem.none),
      now.reading.at,
    );
  }
}
