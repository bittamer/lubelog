import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'design/controls.dart';
import 'platform/page.dart';

final appearanceProvider = NotifierProvider<AppearanceController, ThemeMode>(AppearanceController.new);

/// Light, dark or whatever the device uses. Kept in this browser until account settings exist.
class AppearanceController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.values.asNameMap()[readSavedTheme()] ?? ThemeMode.system;

  void choose(ThemeMode mode) {
    saveTheme(mode.name);
    state = mode;
  }
}

class AppearancePicker extends ConsumerWidget {
  const AppearancePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SegmentedChoice(
    label: 'Appearance',
    options: const {ThemeMode.system: 'System', ThemeMode.light: 'Light', ThemeMode.dark: 'Dark'},
    selected: ref.watch(appearanceProvider),
    onSelected: ref.read(appearanceProvider.notifier).choose,
  );
}
