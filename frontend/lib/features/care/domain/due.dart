import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart' show DistanceProblem, SavedDueOdometer;
import '../../../core/l10n/units.dart';
import '../../history/domain/vehicle_distance.dart';
import '../../statistics/domain/stats_period.dart' show CalendarDate;

/// Where work stands, the least urgent first.
enum DueStatus { planned, onTrack, dueSoon, due, overdue }

/// How far away a date and a distance are, and what that makes the work. The most urgent one counts.
///
/// Every case in fixtures/calculations/reminder_due.json applies. The server has to agree with them
/// once it sends alerts.
class Due {
  const Due._(
    this.status, {
    this.days,
    this.km,
    this.dateCounts = false,
    this.distanceCounts = false,
    this.atMost = false,
  });

  factory Due.of({
    String? date,
    SavedDueOdometer? odometer,
    required DateTime today,
    required VehicleDistance distance,
  }) {
    if (date == null && odometer == null) return const Due._(DueStatus.planned);
    final days = date == null ? null : CalendarDate.fromDateTime(today).daysUntil(CalendarDate.parse(date));
    final (km, atMost) = odometer == null ? (null, false) : _left(odometer, distance);
    final byDate = days == null ? null : _status(days.compareTo(0), soon: days <= soonDays);
    final byDistance = km == null ? null : _status(km.compareTo(Decimal.zero), soon: km <= soonKm);
    // Without a reading nobody knows how far it is, so distance alone raises no alarm.
    final status = [?byDate, ?byDistance, DueStatus.onTrack].reduce((a, b) => a.index >= b.index ? a : b);
    return Due._(
      status,
      days: days,
      km: km,
      dateCounts: byDate == status,
      distanceCounts: byDistance == status,
      atMost: atMost,
    );
  }

  /// When one-off work counts as due soon.
  static const soonDays = 7;
  static final soonKm = Decimal.fromInt(100);

  final DueStatus status;

  /// Calendar days until the date, and kilometres until the odometer shows the number, to a tenth.
  /// Negative once past. Null without that threshold, or without a reading to measure from.
  final int? days;
  final Decimal? km;

  /// Which of the two gives [status].
  final bool dateCounts, distanceCounts;

  /// Whether part of the distance since is unknown, so that less than [km] may be left.
  final bool atMost;

  static DueStatus _status(int sign, {required bool soon}) => switch (sign) {
    < 0 => DueStatus.overdue,
    0 => DueStatus.due,
    _ => soon ? DueStatus.dueSoon : DueStatus.onTrack,
  };

  /// The number belongs to the odometer the vehicle had when it was chosen. Measuring by vehicle
  /// distance from there keeps it right after a replacement or a rollover.
  static (Decimal?, bool) _left(SavedDueOdometer odometer, VehicleDistance distance) {
    final counted = [...distance.readings.where((row) => row.counted)];
    if (counted.isEmpty) return (null, false);
    final before = counted.lastIndexWhere((row) => !row.reading.at.isAfter(odometer.setAt));
    final from = before < 0 ? 0 : before, base = counted[from], now = counted.last;
    final target = DistanceUnit.values.byName(odometer.enteredUnit.value).toKm(Decimal.parse(odometer.enteredValue));
    final left = base.distance! + target - base.reading.km - now.distance!;
    return (left.round(scale: 1), counted.skip(from + 1).any((row) => row.problem != DistanceProblem.none));
  }
}
