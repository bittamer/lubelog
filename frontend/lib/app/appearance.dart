import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/generated/strings.dart';
import 'design/controls.dart';
import 'preferences.dart';

final appearanceProvider = NotifierProvider<AppearanceController, ThemeMode>(AppearanceController.new);

/// Light, dark or whatever the device uses. Kept in this browser for each
/// account until account settings exist.
class AppearanceController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.values.asNameMap()[readChoice(ref, 'theme')] ?? ThemeMode.system;

  void choose(ThemeMode mode) {
    saveChoice(ref, 'theme', mode.name);
    state = mode;
  }
}

class AppearancePicker extends ConsumerWidget {
  const AppearancePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SegmentedChoice(
    label: Strings.of(context).appearance,
    options: {
      ThemeMode.system: Strings.of(context).appearanceSystem,
      ThemeMode.light: Strings.of(context).appearanceLight,
      ThemeMode.dark: Strings.of(context).appearanceDark,
    },
    selected: ref.watch(appearanceProvider),
    onSelected: ref.read(appearanceProvider.notifier).choose,
  );
}
