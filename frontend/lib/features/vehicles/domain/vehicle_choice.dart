import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/platform/page.dart';
import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart';
import 'vehicles.dart';

/// The id picked in the selector, or null for All vehicles. It lasts until the app is reopened or
/// somebody else signs in.
final vehicleChoiceProvider = NotifierProvider<VehicleChoice, String?>(VehicleChoice.new);

class VehicleChoice extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(accountIdProvider);
    return null;
  }

  void choose(String? id) {
    if (id != null) rememberVehicle(ref.read(accountIdProvider), id);
    state = id;
  }
}

/// The vehicle whose dashboard is open, or null for All vehicles. With a single active vehicle
/// there is nothing to choose. A vehicle that was archived or left the garage counts as All.
final chosenVehicleProvider = Provider.autoDispose<Vehicle?>((ref) {
  final active = ref.watch(vehiclesProvider);
  if (active.length == 1) return active.single;
  final id = ref.watch(vehicleChoiceProvider);
  return active.where((vehicle) => vehicle.id == id).firstOrNull;
});

/// The vehicle [account] used last stays in this browser, as a first suggestion for a new record.
void rememberVehicle(String? account, String id) => savePreference(own(account, 'vehicle'), id);

/// The vehicle [account] used last here. When that one is no longer [active], the vehicle it [logged]
/// last stands in.
Vehicle? lastUsedVehicle(String? account, List<Vehicle> active, {String? logged}) {
  Vehicle? find(String? id) => active.where((vehicle) => vehicle.id == id).firstOrNull;
  return find(readPreference(own(account, 'vehicle'))) ?? find(logged) ?? active.firstOrNull;
}
