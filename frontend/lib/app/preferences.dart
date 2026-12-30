import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/formats.dart';
import '../core/l10n/generated/strings.dart';
import '../core/l10n/units.dart';
import '../features/statistics/domain/stats_period.dart';
import '../features/vehicles/domain/vehicles.dart';
import 'installation.dart';
import 'platform/page.dart';

/// The name under which this browser keeps what belongs to one account.
String own(String? account, String name) => account == null ? name : '$name@$account';

/// What this account chose here. The loading and sign-in screens have no account, so they follow
/// the last choice anybody made, and an account that never chose starts with that.
String? readChoice(Ref ref, String name) {
  final account = ref.watch(accountIdProvider);
  final chosen = account == null ? null : readPreference(own(account, name));
  if (chosen != null) savePreference(name, chosen);
  return chosen ?? readPreference(name);
}

void saveChoice(Ref ref, String name, String value) {
  savePreference(name, value);
  savePreference(own(ref.read(accountIdProvider), name), value);
}

/// Language and units, kept in this browser for each account until account settings exist. Appearance
/// sits beside them in appearance.dart. Anything unreadable in storage falls back to the default. For
/// the language that is the installation's, then the device's.
final languageProvider = NotifierProvider<LanguageController, Locale>(LanguageController.new);

class LanguageController extends Notifier<Locale> {
  @override
  Locale build() =>
      _supported(readChoice(ref, 'language')) ??
      _supported(ref.watch(installationProvider.select((installation) => installation.defaultLanguage))) ??
      _device() ??
      const Locale('en');

  void choose(Locale locale) {
    saveChoice(ref, 'language', locale.languageCode);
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
  Units build() {
    // Nothing shows units before sign-in, so one account's never reach another.
    final account = ref.watch(accountIdProvider);
    return Units(
      distance: DistanceUnit.values.asNameMap()[readPreference(own(account, 'distance'))] ?? DistanceUnit.km,
      volume: VolumeUnit.values.asNameMap()[readPreference(own(account, 'volume'))] ?? VolumeUnit.litre,
    );
  }

  void chooseDistance(DistanceUnit unit) {
    savePreference(own(ref.read(accountIdProvider), 'distance'), unit.name);
    state = Units(distance: unit, volume: state.volume);
  }

  void chooseVolume(VolumeUnit unit) {
    savePreference(own(ref.read(accountIdProvider), 'volume'), unit.name);
    state = Units(distance: state.distance, volume: unit);
  }
}

final formatsProvider = Provider((ref) => Formats(ref.watch(languageProvider).languageCode, ref.watch(unitsProvider)));

/// The preferred Stats period for this account, kept under `stats_period` and cleared on sign-out.
final statsPeriodProvider = NotifierProvider<StatsPeriodController, PeriodSelection>(StatsPeriodController.new);

class StatsPeriodController extends Notifier<PeriodSelection> {
  @override
  PeriodSelection build() {
    final account = ref.watch(accountIdProvider);
    return PeriodSelection.decode(readPreference(own(account, 'stats_period'))) ?? PeriodSelection.defaultSelection;
  }

  /// Open a dashboard period without overwriting the saved Stats preference.
  void inspect(PeriodSelection selection) => state = selection;

  void choose(PeriodSelection selection) {
    savePreference(own(ref.read(accountIdProvider), 'stats_period'), selection.encode());
    state = selection;
  }
}

/// After how many days this account no longer trusts an odometer reading to tell how far work still
/// is. Calendar dates never depend on it.
final staleAfterProvider = NotifierProvider<StaleAfter, int>(StaleAfter.new);

class StaleAfter extends Notifier<int> {
  static const choices = [14, 30, 60, 90], standard = 30;

  @override
  int build() {
    final kept = int.tryParse(readPreference(own(ref.watch(accountIdProvider), 'stale_after')) ?? '');
    return choices.contains(kept) ? kept! : standard;
  }

  void choose(int days) {
    savePreference(own(ref.read(accountIdProvider), 'stale_after'), '$days');
    state = days;
  }
}

enum HomeMetric { spending, rate, efficiency, trend }

final hiddenMetricsProvider = NotifierProvider<HiddenMetrics, Set<HomeMetric>>(HiddenMetrics.new);

class HiddenMetrics extends Notifier<Set<HomeMetric>> {
  @override
  Set<HomeMetric> build() {
    final key = own(ref.watch(accountIdProvider), 'dashboard_metrics');
    final names = readPreference(key)?.split(',') ?? const [];
    return {
      for (final metric in HomeMetric.values)
        if (names.contains(metric.name)) metric,
    };
  }

  void show(HomeMetric metric, bool visible) {
    final next = {...state};
    if (visible) {
      next.remove(metric);
    } else {
      next.add(metric);
    }
    savePreference(own(ref.read(accountIdProvider), 'dashboard_metrics'), next.map((m) => m.name).join(','));
    state = next;
  }
}
