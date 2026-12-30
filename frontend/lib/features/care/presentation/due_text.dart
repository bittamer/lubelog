import 'package:decimal/decimal.dart';
import 'package:flutter/widgets.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart' show ReadingUnit, Reminder, RepeatPeriod, SavedRepeat;
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/l10n/units.dart';
import '../domain/due.dart';
import '../domain/recurrence.dart';
import '../domain/reminders.dart';

extension DueLook on DueStatus {
  String label(Strings s) => switch (this) {
    DueStatus.planned => s.careNoDue,
    DueStatus.onTrack => s.careOnTrack,
    DueStatus.dueSoon => s.careDueSoon,
    DueStatus.due => s.careDue,
    DueStatus.overdue => s.careOverdue,
  };

  Color ink(Signal signal) => switch (this) {
    DueStatus.planned || DueStatus.onTrack => signal.muted,
    DueStatus.dueSoon => signal.warn,
    DueStatus.due => signal.action,
    DueStatus.overdue => signal.bad,
  };

  SignalIcons get icon => switch (this) {
    DueStatus.planned => SignalIcons.note,
    DueStatus.onTrack => SignalIcons.care,
    DueStatus.dueSoon => SignalIcons.clock,
    DueStatus.due => SignalIcons.date,
    DueStatus.overdue => SignalIcons.alert,
  };
}

/// How far a date is, such as "12 days left".
String daysText(int days, Strings s) => switch (days) {
  0 => s.careToday,
  > 0 => s.careDaysLeft(days),
  _ => s.careDaysAgo(-days),
};

/// How far a distance is, such as "58 km left".
String kmText(Decimal km, Strings s, Formats f) => switch (km) {
  _ when km == Decimal.zero => s.careDistanceReached,
  _ when km > Decimal.zero => s.careDistanceLeft(f.travelled(km)),
  _ => s.careDistancePast(f.travelled(-km)),
};

/// The status and what gives it, such as "Due soon · 58 km left".
String dueText(Due due, Strings s, Formats f) => [
  due.status.label(s),
  if (due.dateCounts) daysText(due.days!, s),
  if (due.distanceCounts) kmText(due.km!, s, f),
].join(' · ');

/// The same for one item. A paused one says only that, whatever its date and distance.
String careStatus(CareItem item, Strings s, Formats f) => item.paused ? s.carePaused : dueText(item.due, s, f);

Color careInk(CareItem item, Signal signal) => item.paused ? signal.muted : item.due.status.ink(signal);

/// The odometer reading a reminder names, in this person's unit.
String? dueOdometer(Reminder reminder, Formats f) => switch (reminder.dueOdometer) {
  final due? => distanceText(due.enteredValue, due.enteredUnit, f),
  null => null,
};

/// A distance as it was entered, in this person's unit.
String distanceText(String entered, ReadingUnit enteredUnit, Formats f) {
  final value = Decimal.parse(entered), unit = DistanceUnit.values.byName(enteredUnit.value);
  return f.odometerText(f.odometer(value, unit, unit.toKm(value)));
}

/// A date, an odometer reading or either of them.
String? eitherText(String? odometer, String? date, Strings s) =>
    odometer != null && date != null ? s.careEither(odometer, date) : odometer ?? date;

/// How often it repeats, such as "Every 12 months or 5,000 km".
///
/// [byDate] leaves only the time or only the distance.
String repeatText(SavedRepeat repeat, Strings s, Formats f, {bool? byDate}) {
  final distance = byDate ?? false ? null : repeat.distance;
  final time = switch ((repeat.every, repeat.period)) {
    _ when byDate == false => null,
    (final every?, RepeatPeriod.day) => s.careEveryDay(every),
    (final every?, RepeatPeriod.week) => s.careEveryWeek(every),
    (final every?, RepeatPeriod.month) => s.careEveryMonth(every),
    (final every?, RepeatPeriod.year) => s.careEveryYear(every),
    _ => null,
  };
  return s.careEvery(
    eitherText(time, distance == null ? null : distanceText(distance.enteredValue, distance.enteredUnit, f), s)!,
  );
}

/// How far ahead work warns by itself. Without a [rule] it is a one-off, which can have both.
String automaticWarning(Rule? rule, Strings s, Formats f) {
  final days = rule == null || rule.every != null ? s.careDays(Due.soonDays(rule)) : null;
  final km = rule == null || rule.distance != null ? f.travelled(Due.soonKm(rule)) : null;
  return days != null && km != null ? s.careBoth(days, km) : days ?? km!;
}

/// How far ahead its owner wants to know. Null when that is left to the rules.
String? ownWarning(Reminder reminder, Strings s, Formats f) {
  final days = reminder.warnDays == null ? null : s.careDays(reminder.warnDays!);
  final distance = switch (reminder.warnDistance) {
    final ahead? => distanceText(ahead.enteredValue, ahead.enteredUnit, f),
    null => null,
  };
  return days != null && distance != null ? s.careBoth(days, distance) : days ?? distance;
}

/// The status as a lamp. The text beside it says the same.
class StatusLamp extends StatelessWidget {
  const StatusLamp(this.status, {super.key, this.paused = false, this.icon});
  final DueStatus status;
  final bool paused;

  /// Takes the place of the status's own.
  final SignalIcons? icon;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final quiet = paused || status == DueStatus.planned || status == DueStatus.onTrack;
    final (fill, ink) = switch (status) {
      _ when quiet => (signal.panel, signal.muted),
      DueStatus.dueSoon => (Signal.soon, Signal.onSoon),
      DueStatus.overdue => (Signal.over, Signal.onOver),
      _ => (signal.action, signal.onAction),
    };
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: quiet ? Border.all(color: signal.line) : null,
      ),
      child: SignalIcon(paused ? SignalIcons.pause : icon ?? status.icon, size: 20, color: ink),
    );
  }
}
