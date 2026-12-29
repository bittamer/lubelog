import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';

final garageRepositoryProvider = Provider((ref) => GarageRepository(ref.watch(apiProvider)));

/// The signed-in account's personal garage. Keyed by account, so that signing in as someone else
/// can never show the previous person's garage, not even while loading.
final personalGarageProvider = FutureProvider.autoDispose.family<Garage, String>(
  (ref, accountId) async => (await ref.watch(garageRepositoryProvider).garages()).personalGarage,
);

/// Garage calls. Every failure is an [ApiFailure].
class GarageRepository {
  const GarageRepository(this._api);
  final OdometrixApi _api;

  Future<GarageList> garages() => ApiFailure.guard(_api.garages.listGarages);
}
