import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../garage/data/garage_repository.dart';
import '../data/vehicle_repository.dart';

final accountIdProvider = Provider<String?>(
  (ref) => ref.watch(authControllerProvider.select((auth) => auth is SignedIn ? auth.user.id : null)),
);

/// Every vehicle in the personal garage, archived ones too. Keyed by account like the garage, so
/// that signing in as someone else can never show the previous person's vehicles.
final garageVehiclesProvider = AsyncNotifierProvider.autoDispose.family<GarageVehicles, List<Vehicle>, String>(
  GarageVehicles.new,
);

class GarageVehicles extends AsyncNotifier<List<Vehicle>> {
  GarageVehicles(this._accountId);
  final String _accountId;
  int _changes = 0;

  VehicleRepository get _repository => ref.read(vehicleRepositoryProvider);

  @override
  Future<List<Vehicle>> build() async {
    final garage = await ref.watch(personalGarageProvider(_accountId).future);
    return ref.watch(vehicleRepositoryProvider).all(garage.id);
  }

  /// Pick up changes from another device, keeping what is on the screen until they arrive.
  Future<void> refresh() async {
    final garageId = ref.read(personalGarageProvider(_accountId)).value?.id;
    if (garageId == null || !state.hasValue) return;
    final before = _changes;
    try {
      final vehicles = await _repository.all(garageId);
      // An answer from before a change made here would undo it on the screen.
      if (ref.mounted && before == _changes) state = AsyncData(vehicles);
    } on ApiFailure {
      // Being offline changes nothing here.
    }
  }

  Future<Vehicle> create(String submissionId, Map<String, Object?> details) async {
    final garage = await ref.read(personalGarageProvider(_accountId).future);
    return _keep(await _repository.create(garage.id, submissionId, details));
  }

  Future<Vehicle> edit(Vehicle vehicle, Map<String, Object?> changes) async =>
      _keep(await _repository.update(vehicle, changes));

  Future<Vehicle> setArchived(Vehicle vehicle, {required bool archived}) async =>
      _keep(await _repository.setArchived(vehicle, archived: archived));

  Future<Vehicle> replacePhoto(Vehicle vehicle, Uint8List bytes) async =>
      _keep(await _repository.replacePhoto(vehicle, bytes));

  Future<Vehicle> removePhoto(Vehicle vehicle) async => _keep(await _repository.removePhoto(vehicle));

  Future<void> delete(Vehicle vehicle) async {
    try {
      await _repository.delete(vehicle);
    } on ApiFailure catch (failure) {
      // Already gone, as after a first try whose answer was lost.
      if (failure.code != ApiFailure.notFound) rethrow;
    }
    if (!ref.mounted) return;
    _changes++;
    state = AsyncData([...?state.value?.where((other) => other.id != vehicle.id)]);
  }

  Vehicle _keep(Vehicle vehicle) {
    if (!ref.mounted) return vehicle;
    _changes++;
    final vehicles = [...?state.value];
    if (!state.hasValue) {
      // The others are not here yet, and this one alone would pass for the whole garage.
      ref.invalidateSelf();
      return vehicle;
    }
    final at = vehicles.indexWhere((other) => other.id == vehicle.id);
    at < 0 ? vehicles.add(vehicle) : vehicles[at] = vehicle;
    state = AsyncData(vehicles);
    return vehicle;
  }
}

/// The signed-in account's vehicles, or why they are not here yet.
final vehicleListProvider = Provider.autoDispose<AsyncValue<List<Vehicle>>>((ref) {
  final account = ref.watch(accountIdProvider);
  return account == null ? const AsyncLoading() : ref.watch(garageVehiclesProvider(account));
});

/// Vehicles in active use. Empty while they load, so check [vehicleListProvider] before saying
/// that there are none.
final vehiclesProvider = Provider.autoDispose<List<Vehicle>>(
  (ref) => [...?ref.watch(vehicleListProvider).value?.where((vehicle) => vehicle.archivedAt == null)],
);

final archivedVehiclesProvider = Provider.autoDispose<List<Vehicle>>(
  (ref) => [...?ref.watch(vehicleListProvider).value?.where((vehicle) => vehicle.archivedAt != null)],
);

/// A photo, loaded with the session cookie. The version makes a replaced photo load again.
typedef PhotoKey = ({String garageId, String vehicleId, String version});
final vehiclePhotoProvider = FutureProvider.autoDispose.family<Uint8List, PhotoKey>(
  (ref, key) => ref.watch(vehicleRepositoryProvider).photo(key.garageId, key.vehicleId),
);

extension PowertrainEnergy on Powertrain {
  bool get takesFuel => this != Powertrain.batteryElectric;
  bool get plugsIn => this == Powertrain.batteryElectric || this == Powertrain.plugInHybrid;
}
