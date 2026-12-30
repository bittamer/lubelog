import 'package:decimal/decimal.dart';
import 'package:rational/rational.dart';

import '../../../core/api/generated/odometrix_api.dart' show RepeatPeriod, SavedDueOdometer, SavedRepeat;
import '../../../core/l10n/units.dart';
import '../../statistics/domain/stats_period.dart' show CalendarDate;

/// A number on an odometer. The moment tells which odometer it means after a replacement.
class Mark {
  const Mark(this.value, this.unit, this.at);

  static Mark? saved(SavedDueOdometer? due) => due == null
      ? null
      : Mark(Decimal.parse(due.enteredValue), DistanceUnit.values.byName(due.enteredUnit.value), due.setAt);

  final Decimal value;
  final DistanceUnit unit;
  final DateTime at;
}

/// How often work repeats: by time, by distance or by whichever comes first.
///
/// Fixed targets stay on their own grid. Any other counts from when the work was really done. The
/// server computes the same in backend/apps/care/recurrence.py. Both have to agree with
/// fixtures/calculations/schedule_next.json. See docs/adr/0037-maintenance-schedules.md.
class Rule {
  const Rule({this.every, this.period, this.distance, this.unit, this.fixed = false});

  static Rule? saved(SavedRepeat? repeat) => repeat == null
      ? null
      : Rule(
          every: repeat.every,
          period: repeat.period,
          distance: repeat.distance == null ? null : Decimal.parse(repeat.distance!.enteredValue),
          unit: repeat.distance == null ? null : DistanceUnit.values.byName(repeat.distance!.enteredUnit.value),
          fixed: repeat.fixed,
        );

  /// Both or neither, as with [distance] and [unit].
  final int? every;
  final RepeatPeriod? period;
  final Decimal? distance;
  final DistanceUnit? unit;
  final bool fixed;

  /// The date after work done on [doneOn], or null when time does not count.
  ///
  /// A fixed rule goes on from [target], the date it was due, and skips dates that have passed as
  /// well. Counting from [anchor], where the grid began, keeps the 31st after a short month.
  CalendarDate? nextDate(CalendarDate doneOn, {CalendarDate? target, CalendarDate? anchor}) {
    final (every, period) = (this.every, this.period);
    if (every == null || period == null) return null;
    var start = doneOn, after = doneOn;
    if (fixed) {
      start = anchor ?? target ?? doneOn;
      if (target != null && target > doneOn) after = target;
    }
    var steps = _wholeSteps(start, after, every, period);
    if (steps < 1) steps = 1;
    var due = _later(start, every * steps, period);
    while (due <= after) {
      due = _later(start, every * ++steps, period);
    }
    return due;
  }

  /// The number after work done at [done], or null when distance does not count.
  ///
  /// Null as well without a reading. Then the distance waits, and no older reading stands in. A fixed
  /// rule goes on from [target], the number it was due at. [leftKm] is how far that still was,
  /// negative once past, measured in vehicle distance as Due does.
  Mark? nextMark(Mark? done, {Mark? target, Decimal? leftKm}) {
    final (distance, unit) = (this.distance, this.unit);
    if (distance == null || unit == null || done == null) return null;
    var start = done, steps = BigInt.one;
    if (fixed && target != null) {
      final passed = (-(leftKm ?? Decimal.zero)).toRational() / unit.toKm(distance).toRational();
      start = target;
      if (passed >= Rational.one) steps = passed.floor() + BigInt.one;
    }
    var added = distance.toRational() * Rational(steps);
    final perMile = DistanceUnit.kmPerMile.toRational();
    if (start.unit != unit) added = start.unit == DistanceUnit.mi ? added / perMile : added * perMile;
    final tenths = ((start.value.toRational() + added) * Rational.fromInt(10)).round();
    return Mark(Decimal.fromBigInt(tenths).shift(-1), start.unit, start.at);
  }

  /// One interval before [target], or null when time does not count.
  CalendarDate? dateBefore(CalendarDate target) =>
      every == null || period == null ? null : _later(target, -every!, period!);

  /// How long the interval counts when a warning is a share of it. The due date uses the calendar.
  int? get nominalDays => switch ((every, period)) {
    (final every?, final period?) => every * _days(period),
    _ => null,
  };

  /// The exact distance between two targets in kilometres.
  Decimal? get distanceKm => distance == null ? null : unit!.toKm(distance!);

  static int _days(RepeatPeriod period) => switch (period) {
    RepeatPeriod.day => 1,
    RepeatPeriod.week => 7,
    RepeatPeriod.month => 30,
    RepeatPeriod.year => 365,
  };

  static int _months(RepeatPeriod period) => period == RepeatPeriod.year ? 12 : 1;

  /// Never more than it takes to pass [after], so that a long gap needs no long search.
  static int _wholeSteps(CalendarDate start, CalendarDate after, int every, RepeatPeriod period) => switch (period) {
    RepeatPeriod.day || RepeatPeriod.week => start.daysUntil(after) ~/ (every * _days(period)),
    _ => ((after.year - start.year) * 12 + after.month - start.month) ~/ (every * _months(period)),
  };

  /// The same day [count] periods on, or the last one of a month too short for it.
  static CalendarDate _later(CalendarDate start, int count, RepeatPeriod period) {
    if (period == RepeatPeriod.day || period == RepeatPeriod.week) return start.addDays(count * _days(period));
    final months = start.year * 12 + start.month - 1 + count * _months(period);
    final year = months ~/ 12, month = months % 12 + 1, last = CalendarDate.daysInMonth(year, month);
    return CalendarDate(year, month, start.day < last ? start.day : last);
  }
}
