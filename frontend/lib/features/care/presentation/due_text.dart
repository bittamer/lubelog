import 'package:decimal/decimal.dart';
import 'package:flutter/widgets.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart' show Reminder;
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/l10n/units.dart';
import '../domain/due.dart';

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
}

/// The status and what gives it, such as "Due soon · 58 km left".
String dueText(Due due, Strings s, Formats f) => [
  due.status.label(s),
  if (due.dateCounts)
    switch (due.days!) {
      0 => s.careToday,
      final days when days > 0 => s.careDaysLeft(days),
      final days => s.careDaysAgo(-days),
    },
  if (due.distanceCounts)
    switch (due.km!) {
      final km when km == Decimal.zero => s.careDistanceReached,
      final km when km > Decimal.zero => s.careDistanceLeft(f.travelled(km)),
      final km => s.careDistancePast(f.travelled(-km)),
    },
].join(' · ');

/// The odometer reading a reminder names, in this person's unit.
String? dueOdometer(Reminder reminder, Formats f) => switch (reminder.dueOdometer) {
  final due? => f.odometerText(
    f.odometer(
      Decimal.parse(due.enteredValue),
      DistanceUnit.values.byName(due.enteredUnit.value),
      Decimal.parse(due.odometerKm),
    ),
  ),
  null => null,
};

/// The status as a lamp. The text beside it says the same.
class StatusLamp extends StatelessWidget {
  const StatusLamp(this.status, {super.key});
  final DueStatus status;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final (icon, fill, ink) = switch (status) {
      DueStatus.planned => (SignalIcons.note, signal.panel, signal.muted),
      DueStatus.onTrack => (SignalIcons.care, signal.panel, signal.muted),
      DueStatus.dueSoon => (SignalIcons.clock, Signal.soon, Signal.onSoon),
      DueStatus.due => (SignalIcons.date, signal.action, signal.onAction),
      DueStatus.overdue => (SignalIcons.alert, Signal.over, Signal.onOver),
    };
    final quiet = status == DueStatus.planned || status == DueStatus.onTrack;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: quiet ? Border.all(color: signal.line) : null,
      ),
      child: SignalIcon(icon, size: 20, color: ink),
    );
  }
}
