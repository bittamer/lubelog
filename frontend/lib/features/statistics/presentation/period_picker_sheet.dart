import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart' show StatsPeriod;
import '../../../core/clock.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/stats_period.dart';

/// Human-readable label for a [StatsPeriod] preset.
String presetLabel(StatsPeriod preset, Strings strings) => switch (preset) {
  StatsPeriod.thisMonth => strings.statsPeriodThisMonth,
  StatsPeriod.lastMonth => strings.statsPeriodLastMonth,
  StatsPeriod.last3Months => strings.statsPeriodLast3Months,
  StatsPeriod.last6Months => strings.statsPeriodLast6Months,
  StatsPeriod.last12Months => strings.statsPeriodLast12Months,
  StatsPeriod.thisYear => strings.statsPeriodThisYear,
  StatsPeriod.allTime => strings.statsPeriodAllTime,
  StatsPeriod.custom => strings.statsPeriodCustom,
};

/// Label shown on the period selector button.
String periodSelectionLabel(PeriodSelection selection, Strings strings, Formats formats) {
  if (selection.preset == StatsPeriod.custom && selection.customStart != null && selection.customEnd != null) {
    final start = formats.date(selection.customStart!.iso);
    final end = formats.date(selection.customEnd!.iso);
    return start == end ? start : '$start – $end';
  }
  return presetLabel(selection.preset, strings);
}

/// Opens the modal sheet to pick a Stats period preset or custom date range.
Future<void> showPeriodPickerSheet(BuildContext context, WidgetRef ref) {
  final signal = Signal.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: signal.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (context) => const _PeriodPickerSheet(),
  );
}

class _PeriodPickerSheet extends ConsumerStatefulWidget {
  const _PeriodPickerSheet();

  @override
  ConsumerState<_PeriodPickerSheet> createState() => _PeriodPickerSheetState();
}

class _PeriodPickerSheetState extends ConsumerState<_PeriodPickerSheet> {
  late bool _showCustom;
  late CalendarDate _start;
  late CalendarDate _end;
  String? _error;

  @override
  void initState() {
    super.initState();
    final current = ref.read(statsPeriodProvider);
    final today = CalendarDate.fromDateTime(ref.read(clockProvider)().toLocal());
    final resolved = current.resolve(today) ?? DateSpan(today.addDays(-30), today);
    _showCustom = current.preset == StatsPeriod.custom;
    _start = current.customStart ?? resolved.start;
    _end = current.customEnd ?? resolved.end;
  }

  Future<void> _pickDate({required bool isStart}) async {
    final today = CalendarDate.fromDateTime(ref.read(clockProvider)().toLocal());
    final initial = isStart ? _start : _end;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.asLocal,
      firstDate: DateTime(1970),
      lastDate: DateTime(today.year + 1, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _start = CalendarDate.fromDateTime(picked);
      } else {
        _end = CalendarDate.fromDateTime(picked);
      }
      _error = null;
    });
  }

  void _applyCustom() {
    if (_start > _end) {
      setState(() => _error = Strings.of(context).statsDateOrderError);
      return;
    }
    ref.read(statsPeriodProvider.notifier).choose(PeriodSelection.custom(_start, _end));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final current = ref.watch(statsPeriodProvider);
    const presets = [
      StatsPeriod.thisMonth,
      StatsPeriod.lastMonth,
      StatsPeriod.last3Months,
      StatsPeriod.last6Months,
      StatsPeriod.last12Months,
      StatsPeriod.thisYear,
      StatsPeriod.allTime,
    ];

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 480, maxHeight: MediaQuery.sizeOf(context).height * 0.9),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        strings.statsPeriod,
                        style: sans(18, weight: FontWeight.w600, color: signal.ink),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(touchTarget, touchTarget),
                      padding: EdgeInsets.zero,
                      foregroundColor: signal.muted,
                    ),
                    child: Semantics(
                      label: strings.close,
                      child: SignalIcon(SignalIcons.close, color: signal.muted),
                    ),
                  ),
                ],
              ),
              for (final preset in presets)
                _PresetRow(
                  label: presetLabel(preset, strings),
                  selected: !_showCustom && current.preset == preset,
                  onPressed: () {
                    ref.read(statsPeriodProvider.notifier).choose(PeriodSelection.preset(preset));
                    Navigator.of(context).pop();
                  },
                ),
              _PresetRow(
                label: strings.statsPeriodCustom,
                selected: _showCustom,
                onPressed: () => setState(() => _showCustom = true),
              ),
              if (_showCustom) ...[
                const SizedBox(height: Space.md),
                DateField(
                  label: strings.statsStartDate,
                  value: formats.date(_start.iso),
                  onPressed: () => _pickDate(isStart: true),
                ),
                const SizedBox(height: Space.md),
                DateField(
                  label: strings.statsEndDate,
                  value: formats.date(_end.iso),
                  onPressed: () => _pickDate(isStart: false),
                  problem: _error,
                ),
                const SizedBox(height: Space.lg),
                ActionButton(label: strings.statsApplyDates, onPressed: _applyCustom),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetRow extends StatelessWidget {
  const _PresetRow({required this.label, required this.selected, required this.onPressed});

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(double.infinity, 52)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: Space.sm)),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
            shape: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? RoundedRectangleBorder(
                      borderRadius: Radii.control,
                      side: BorderSide(color: signal.ink, width: 2),
                    )
                  : LinearBorder.top(side: BorderSide(color: signal.line)),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: sans(
                    15,
                    weight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? signal.action : signal.ink,
                  ),
                ),
              ),
              if (selected) SignalIcon(SignalIcons.check, size: 18, color: signal.action),
            ],
          ),
        ),
      ),
    );
  }
}
