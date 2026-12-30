import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../history/domain/corrections.dart';
import '../domain/fuel.dart';
import 'capture_draft.dart';

class FuelDraft {
  final total = TextEditingController(), volume = TextEditingController(), price = TextEditingController();
  final grade = TextEditingController(), station = TextEditingController();
  FillEnum fill = FillEnum.unknown;
  bool missed = false;
  bool _gradeEdited = false;
  String? _vehicle;

  CaptureDraft? _capture;
  void bind(CaptureDraft draft) {
    _capture = draft;
    _gradeEdited = draft.values.containsKey('grade');
    if (_gradeEdited) grade.text = draft.values['grade']! as String;
    draft.bind({'total': total, 'volume': volume, 'price': price, 'station': station});
    if (draft.values['fill'] case final String name) fill = FillEnum.values.byName(name);
    missed = draft.values['missed'] == true;
  }

  void restore(Fuel detail, String? amount, Formats formats) {
    _gradeEdited = true;
    grade.text = detail.grade;
    station.text = detail.station;
    fill = detail.fill ?? FillEnum.unknown;
    missed = detail.missed;
    if (detail.calculated != CalculatedEnum.total) total.text = editNumber(formats, amount);
    if (detail.calculated != CalculatedEnum.volume) volume.text = editNumber(formats, detail.volume);
    if (detail.calculated != CalculatedEnum.unitPrice) price.text = editNumber(formats, detail.unitPrice);
  }

  void suggestGrade(String id, List<Fuel> recent) {
    if (_vehicle != id) {
      _vehicle = id;
      if (!_gradeEdited) grade.clear();
    }
    if (!_gradeEdited && grade.text.isEmpty && recent.isNotEmpty) {
      grade.text = recent.first.grade;
      // Keep the grade with the next input without creating a draft just by opening the form.
      _capture?.values['grade'] = grade.text;
    }
  }

  void dispose() {
    for (final controller in [total, volume, price, grade, station]) {
      controller.dispose();
    }
  }

  FuelAmounts? amounts(Formats formats) {
    for (final field in [total, volume, price]) {
      if (field.text.trim().isNotEmpty && formats.read(field.text) == null) return null;
    }
    return FuelAmounts.calculate(
      volume: formats.read(volume.text),
      price: formats.read(price.text),
      total: formats.read(total.text),
    );
  }

  String? problem(Strings strings, Formats formats) {
    if (total.text.trim().isEmpty && volume.text.trim().isEmpty) return strings.fuelRequired;
    if (amounts(formats) == null) return strings.fuelInvalid;
    if (grade.text.trim().length > 100 || station.text.trim().length > 200) return strings.fuelTooLong;
    return null;
  }

  Fuel detail(Formats formats, FuelAmounts amounts) => Fuel(
    volume: amounts.volume?.toString(),
    unit: UnitEnum.fromJson(formats.units.volume.name),
    unitPrice: amounts.price?.toString(),
    calculated: amounts.calculated,
    grade: grade.text.trim(),
    station: station.text.trim(),
    fill: fill,
    missed: missed,
  );
}

class FuelFields extends StatefulWidget {
  const FuelFields(this.draft, this.recent, this.currency, this.formats, {super.key});
  final FuelDraft draft;
  final List<Fuel> recent;
  final String currency;
  final Formats formats;
  @override
  State<FuelFields> createState() => _FuelFieldsState();
}

class _FuelFieldsState extends State<FuelFields> {
  void _update() => setState(() {});
  @override
  Widget build(BuildContext context) {
    final d = widget.draft, s = Strings.of(context), f = widget.formats;
    final unit = f.volumeUnit;
    final a = d.amounts(f);
    const gap = SizedBox(height: Space.md);
    Widget number(String label, TextEditingController controller) => LabelledField(
      label: label,
      controller: controller,
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      onChanged: _update,
    );
    Widget suggested(String label, TextEditingController controller, Iterable<String> options) {
      final choices = options.where((text) => text.isNotEmpty && text != controller.text).toSet().take(3);
      void changed() {
        if (controller == d.grade) {
          d._gradeEdited = true;
          d._capture?.put('grade', d.grade.text);
        }
        _update();
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabelledField(label: label, controller: controller, onChanged: changed),
          if (choices.isNotEmpty)
            Wrap(
              children: [
                for (final text in choices)
                  TextButton(
                    onPressed: () {
                      controller.text = text;
                      changed();
                    },
                    child: Text(text),
                  ),
              ],
            ),
        ],
      );
    }

    final previous = widget.recent
        .where(
          (item) =>
              item.unit.value == f.units.volume.name &&
              item.grade.toLowerCase() == d.grade.text.trim().toLowerCase() &&
              item.unitPrice != null,
        )
        .firstOrNull
        ?.unitPrice;
    final computed = switch (a?.calculated) {
      CalculatedEnum.total => '${s.fuelTotal} · ${widget.currency} ${f.write(a!.total!)}',
      CalculatedEnum.unitPrice => '${s.fuelPrice} · ${widget.currency} ${f.write(a!.price!)}/$unit',
      CalculatedEnum.volume => '${s.fuelVolume} · ${f.write(a!.volume!)} $unit',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        number(s.inUnit(s.fuelTotal, widget.currency), d.total),
        gap,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Space.md,
          children: [
            Expanded(child: number(s.inUnit(s.fuelVolume, unit), d.volume)),
            Expanded(child: number('${s.fuelPrice} / $unit', d.price)),
          ],
        ),
        if (computed != null) ...[
          gap,
          Semantics(
            liveRegion: true,
            child: Text('${s.fuelCalculated} · $computed', style: sans(15, color: Signal.of(context).action)),
          ),
        ] else if (previous != null && d.price.text.isEmpty)
          TextButton(
            onPressed: () => setState(() => d.price.text = f.write(Decimal.parse(previous))),
            child: Text('${s.previousPrice} · ${widget.currency} ${f.write(Decimal.parse(previous))}/$unit'),
          ),
        gap,
        suggested(s.fuelGrade, d.grade, widget.recent.map((item) => item.grade)),
      ],
    );
  }
}

class FuelOptions extends StatefulWidget {
  const FuelOptions(this.draft, this.recent, {super.key});
  final FuelDraft draft;
  final List<Fuel> recent;
  @override
  State<FuelOptions> createState() => _FuelOptionsState();
}

class _FuelOptionsState extends State<FuelOptions> {
  @override
  Widget build(BuildContext context) {
    final d = widget.draft, s = Strings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedChoice(
          label: s.fuelLevel,
          options: {FillEnum.unknown: s.fillUnknown, FillEnum.partial: s.fillPartial, FillEnum.full: s.fillFull},
          selected: d.fill,
          onSelected: (fill) => setState(() {
            d.fill = fill;
            d._capture?.put('fill', fill.name);
          }),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.fuelMissed),
          value: d.missed,
          onChanged: (value) => setState(() {
            d.missed = value!;
            d._capture?.put('missed', value);
          }),
        ),
        LabelledField(label: s.fuelStation, controller: d.station),
        Wrap(
          children: [
            for (final name
                in widget.recent.map((item) => item.station).where((name) => name.isNotEmpty).toSet().take(3))
              TextButton(onPressed: () => d.station.text = name, child: Text(name)),
          ],
        ),
      ],
    );
  }
}
