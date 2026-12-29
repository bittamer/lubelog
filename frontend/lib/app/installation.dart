import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_failure.dart';
import '../core/api/generated/odometrix_api.dart';
import '../core/api/transport.dart';
import '../features/auth/presentation/auth_controller.dart';
import 'platform/page.dart';

/// What the administrator decided for every client at /admin/. Asked once at every start.
final installationProvider = NotifierProvider<InstallationController, Installation>(InstallationController.new);

class InstallationController extends Notifier<Installation> {
  static const _language = 'default-language';

  /// The server's own defaults, with the language it named last time.
  @override
  Installation build() =>
      Installation(defaultLanguage: readPreference(_language), offlineDays: 30, attachmentMaxMb: 15);

  /// Without a timely answer, what was known before still counts, and a late answer still applies.
  Future<void> load() async {
    final asking = ApiFailure.guard(ref.read(apiProvider).system.getInstallation);
    try {
      _apply(await asking.timeout(AuthController.patience));
    } on TimeoutException {
      unawaited(asking.then(_apply, onError: (_) {}));
    } on ApiFailure {
      // The server still refuses whatever breaks its rules.
    }
  }

  void _apply(Installation answer) {
    if (!ref.mounted) return;
    if (answer.defaultLanguage != state.defaultLanguage) savePreference(_language, answer.defaultLanguage ?? '');
    state = answer;
  }
}
