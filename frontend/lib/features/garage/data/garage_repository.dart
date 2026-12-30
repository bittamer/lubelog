import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';
import '../../../core/storage/local_store.dart';
import '../../auth/presentation/auth_controller.dart';

final garageRepositoryProvider = Provider((ref) => GarageRepository(ref.watch(apiProvider)));

/// The signed-in account's personal garage. Keyed by account, so that signing in as someone else
/// can never show the previous person's garage, not even while loading.
///
/// It starts with this device's copy. [PersonalGarage.refresh] brings what the server says.
final personalGarageProvider = AsyncNotifierProvider.autoDispose.family<PersonalGarage, Garage, String>(
  PersonalGarage.new,
);

class PersonalGarage extends AsyncNotifier<Garage> {
  PersonalGarage(this._accountId);
  final String _accountId;

  @override
  Future<Garage> build() async => await ref.watch(localStoreProvider(_accountId)).garage() ?? await _fetch();

  /// Throws [ApiFailure] without an answer, and then changes nothing.
  Future<Garage> refresh() async {
    final garage = await _fetch();
    if (ref.mounted) state = AsyncData(garage);
    return garage;
  }

  Future<Garage> _fetch() async {
    final garage = (await ref.read(garageRepositoryProvider).garages()).personalGarage;
    if (ref.mounted && ref.read(keepsCopiesProvider)) {
      unawaited(ref.read(localStoreProvider(_accountId)).keepGarage(garage));
    }
    return garage;
  }

  /// Persist garage name and/or currency on the server and refresh the local copy.
  Future<Garage> updateSettings({String? name, String? currency}) async {
    final current = state.value ?? await _fetch();
    try {
      final updated = await ref.read(garageRepositoryProvider).updateGarage(current.id, name: name, currency: currency);
      if (ref.mounted) {
        if (ref.read(keepsCopiesProvider)) {
          await ref.read(localStoreProvider(_accountId)).keepGarage(updated);
        }
        state = AsyncData(updated);
      }
      return updated;
    } on ApiFailure catch (failure) {
      if (failure.code == ApiFailure.currencyLocked && ref.mounted) {
        try {
          await refresh();
        } on Object {
          // Keep the original refusal so the screen reports why it failed.
        }
      }
      rethrow;
    }
  }
}

/// Garage calls. Every failure is an [ApiFailure].
class GarageRepository {
  const GarageRepository(this._api);
  final OdometrixApi _api;

  Future<GarageList> garages() => ApiFailure.guard(_api.garages.listGarages);

  Future<Garage> updateGarage(String garageId, {String? name, String? currency}) => ApiFailure.guard(
    () => _api.garages.updateGarage(
      garageId: garageId,
      body: PatchedGarageSettingsRequest(name: name, currency: currency),
    ),
  );
}
