import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/generated/odometrix_api.dart' show Vehicle;
import '../../../core/clock.dart';
import '../../care/domain/reminders.dart';
import '../../history/domain/timeline.dart';
import '../../statistics/domain/stats_period.dart' show CalendarDate;
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import 'notification_preferences.dart';

/// When to ask for an odometer reading.
///
/// The server computes the same in backend/apps/notifications/prompts.py. Both have to agree with
/// fixtures/calculations/odometer_prompt.json.
abstract final class OdometerPrompt {
  /// How many days ago the latest day to ask on was, every [days] days from the day it was [chosen].
  /// Null before the first one.
  static int? askedAgo(CalendarDate chosen, int days, CalendarDate today) {
    final since = chosen.daysUntil(today);
    return since < days ? null : since % days;
  }

  /// Whether a vehicle read on [last] had gone [days] days without a reading by then. A reading noted
  /// since answers the question.
  static bool wantsReading(CalendarDate last, CalendarDate today, {required int askedAgo, required int days}) =>
      last.daysUntil(today) - askedAgo >= days;
}

/// A vehicle whose odometer has gone unread for as long as its owner chose.
typedef UnreadOdometer = ({Vehicle vehicle, DateTime? last});

/// What Care asks about, for the chosen vehicle or all of them. Empty unless the prompt is on.
final odometerPromptProvider = Provider.autoDispose<List<UnreadOdometer>>((ref) {
  final chosen = ref.watch(chosenNotificationsProvider);
  final days = chosen?.odometerDays, from = chosen?.odometerFrom;
  if (chosen == null || days == null || from == null || !ref.watch(managesCareProvider)) return const [];
  final today = CalendarDate.fromDateTime(ref.watch(clockProvider)());
  final askedAgo = OdometerPrompt.askedAgo(CalendarDate.parse(from), days, today);
  if (askedAgo == null) return const [];
  final shown = ref.watch(chosenVehicleProvider);
  return [
    for (final vehicle in ref.watch(vehiclesProvider))
      // A device without the whole history may lack the last reading.
      if ((shown == null || shown.id == vehicle.id) &&
          chosen.covers(vehicle.id) &&
          ref.watch(historyCompleteProvider(vehicle.id)))
        if (ref.watch(vehicleDistanceProvider(vehicle.id)).latest?.reading.at.toLocal() case final last
            when OdometerPrompt.wantsReading(
              CalendarDate.fromDateTime(last ?? vehicle.createdAt.toLocal()),
              today,
              askedAgo: askedAgo,
              days: days,
            ))
          (vehicle: vehicle, last: last),
  ];
});
