import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform/page.dart';
import '../clock.dart';

/// Whether the browser promised not to clear this device's storage by itself. Null when it cannot say.
final storageProtectionProvider = AsyncNotifierProvider<StorageProtection, bool?>(StorageProtection.new);

class StorageProtection extends AsyncNotifier<bool?> {
  static const _asked = 'storage-asked', _pause = Duration(days: 7);

  @override
  Future<bool?> build() => keepsStorage(ask: false);

  /// Ask for that promise. Most browsers decide by how much the app is used, so a refusal is worth
  /// another try later. Firefox asks the owner, so not at every launch.
  Future<void> request() async {
    if (await future != false) return;
    final now = ref.read(clockProvider)();
    final last = DateTime.tryParse(readPreference(_asked) ?? '');
    if (last != null && now.difference(last).abs() < _pause) return;
    savePreference(_asked, now.toUtc().toIso8601String());
    state = AsyncData(await keepsStorage(ask: true));
  }
}
