import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/formats.dart';
import '../core/l10n/generated/strings.dart';
import '../core/l10n/units.dart';
import 'installation.dart';
import 'platform/page.dart';

/// Language and units, kept in this browser until account settings exist. Appearance sits beside
/// them in appearance.dart. Anything unreadable in storage falls back to the default. For the
/// language that is the installation's, then the device's.
final languageProvider = NotifierProvider<LanguageController, Locale>(LanguageController.new);

class LanguageController extends Notifier<Locale> {
  @override
  Locale build() =>
      _supported(readPreference('language')) ??
      _supported(ref.watch(installationProvider.select((installation) => installation.defaultLanguage))) ??
      _device() ??
      const Locale('en');

  void choose(Locale locale) {
    savePreference('language', locale.languageCode);
    state = locale;
  }

  static Locale? _device() => WidgetsBinding.instance.platformDispatcher.locales
      .map((locale) => _supported(locale.languageCode))
      .nonNulls
      .firstOrNull;

  static Locale? _supported(String? code) =>
      Strings.supportedLocales.where((locale) => locale.languageCode == code).firstOrNull;
}

final unitsProvider = NotifierProvider<UnitsController, Units>(UnitsController.new);

class UnitsController extends Notifier<Units> {
  @override
  Units build() => Units(
    distance: DistanceUnit.values.asNameMap()[readPreference('distance')] ?? DistanceUnit.km,
    volume: VolumeUnit.values.asNameMap()[readPreference('volume')] ?? VolumeUnit.litre,
  );

  void chooseDistance(DistanceUnit unit) {
    savePreference('distance', unit.name);
    state = Units(distance: unit, volume: state.volume);
  }

  void chooseVolume(VolumeUnit unit) {
    savePreference('volume', unit.name);
    state = Units(distance: state.distance, volume: unit);
  }
}

final formatsProvider = Provider((ref) => Formats(ref.watch(languageProvider).languageCode, ref.watch(unitsProvider)));
