import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'due.dart';
import 'recurrence.dart';
import 'reminders.dart';

/// The work Home points at, and how much more needs attention.
class CareCue {
  const CareCue(this.item, {required this.more});
  final CareItem item;

  /// How many others are due soon, due or overdue.
  final int more;

  bool get urgent => item.group == CareGroup.attention;

  /// How much of all this needs attention.
  int get attention => more + (urgent ? 1 : 0);

  /// The most urgent of [items], then the one with the nearest threshold.
  ///
  /// Paused and snoozed work stays quiet here, and so does work without anything to measure. Care
  /// still lists them all.
  static CareCue? of(Iterable<CareItem> items) {
    final audible = [
      for (final item in items)
        if (!item.paused && !item.snoozed && (item.due.days != null || item.due.km != null)) item,
    ];
    if (audible.isEmpty) return null;
    final first = audible.reduce((a, b) => _compare(b, a) < 0 ? b : a);
    return CareCue(first, more: audible.where((item) => item != first && item.group == CareGroup.attention).length);
  }

  static int _compare(CareItem a, CareItem b) {
    final status = b.due.status.index.compareTo(a.due.status.index);
    return status != 0 ? status : _nearness(a.due).compareTo(_nearness(b.due));
  }

  /// Puts a date and a distance in one order, never on the screen. Care warns at most 30 days or
  /// 500 km ahead, so those count as equally far.
  static double _nearness(Due due) => [
    if (due.days case final days?) days.toDouble(),
    if (due.km case final km?) km.toDouble() * 30 / 500,
  ].reduce((a, b) => a < b ? a : b);
}

/// The cue for one vehicle, or with null for all active ones. Null when there is nothing to say or
/// the reminders are not here.
final careCueProvider = Provider.autoDispose.family<CareCue?, String?>(
  (ref, vehicleId) => CareCue.of(
    (ref.watch(careProvider) ?? const []).where((item) => vehicleId == null || item.vehicle.id == vehicleId),
  ),
);

/// How much of a repeating interval is left. Its whole length is the maximum, so one-off work and
/// a threshold that does not repeat have none.
class CareGauge {
  const CareGauge._({required this.left, required this.soon, required this.byDate});

  /// Between 0, where the work is due, and 1, one whole interval ahead.
  final double left;

  /// Where the warning begins, on the same scale.
  final double soon;

  /// Whether time or distance is what counts.
  final bool byDate;

  static CareGauge? of(CareItem item) {
    final CareItem(:due, :reminder) = item;
    final rule = Rule.saved(reminder.repeat);
    if (rule == null) return null;
    final byDate = switch ((due.days, rule.nominalDays)) {
      (final left?, final whole?) when due.dateCounts => CareGauge._(
        left: _share(left, whole),
        soon: _share(reminder.warnDays ?? Due.soonDays(rule), whole),
        byDate: true,
      ),
      _ => null,
    };
    final byDistance = switch ((due.km, rule.distanceKm)) {
      (final left?, final whole?) when due.distanceCounts && whole > Decimal.zero => CareGauge._(
        left: _share(left.toDouble(), whole.toDouble()),
        soon: _share((Due.ownWarnKm(reminder) ?? Due.soonKm(rule)).toDouble(), whole.toDouble()),
        byDate: false,
      ),
      _ => null,
    };
    if (byDate == null || byDistance == null) return byDate ?? byDistance;
    return byDistance.left < byDate.left ? byDistance : byDate;
  }

  static double _share(num part, num whole) => (part / whole).clamp(0, 1).toDouble();
}
