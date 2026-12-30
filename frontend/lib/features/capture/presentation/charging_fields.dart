import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../history/domain/corrections.dart';
import '../domain/charging.dart';
import 'capture_draft.dart';

typedef SessionInput = ({Charging detail, Decimal? total, String currency});

/// The form keeps unconfirmed edits separate from the last tariffs in local history.
class ChargingFields extends StatefulWidget {
  const ChargingFields({
    super.key,
    this.capture,
    this.initial,
    required this.formats,
    required this.currency,
    required this.history,
  });
  final CaptureDraft? capture;
  final LocalRecord? initial;
  final Formats formats;
  final String currency;
  final List<LocalRecord> history;

  @override
  State<ChargingFields> createState() => ChargingFieldsState();
}

class ChargingFieldsState extends State<ChargingFields> {
  final _energy = TextEditingController(), _tariff = TextEditingController(), _cost = TextEditingController();
  final _power = TextEditingController(), _minutes = TextEditingController();
  final _start = TextEditingController(), _end = TextEditingController();
  LocationEnum _location = LocationEnum.home;
  CurrentEnum? _current;

  @override
  void initState() {
    super.initState();
    if (widget.capture case final draft?) {
      draft.bind({
        'energy': _energy,
        'tariff': _tariff,
        'cost': _cost,
        'power': _power,
        'minutes': _minutes,
        'start': _start,
        'end': _end,
      });
      if (draft.values['location'] case final String location) _location = LocationEnum.values.byName(location);
      if (draft.values['current'] case final String current) _current = CurrentEnum.values.byName(current);
    }
    final record = widget.initial;
    if (record == null) return;
    final detail = record.session!;
    _location = detail.location;
    _current = detail.current;
    _energy.text = editNumber(widget.formats, detail.energyKwh);
    _power.text = editNumber(widget.formats, detail.powerKw);
    _tariff.text = editNumber(widget.formats, detail.tariffPerKwh);
    _cost.text = editNumber(widget.formats, record.totalAmount);
    _minutes.text = detail.durationMinutes?.toString() ?? '';
    _start.text = detail.batteryStart?.toString() ?? '';
    _end.text = detail.batteryEnd?.toString() ?? '';
  }

  @override
  void dispose() {
    for (final field in [_energy, _tariff, _cost, _power, _minutes, _start, _end]) {
      field.dispose();
    }
    super.dispose();
  }

  Decimal? get _calculated {
    final energy = widget.formats.read(_energy.text), tariff = widget.formats.read(_tariff.text);
    return energy == null || tariff == null || _cost.text.trim().isNotEmpty ? null : chargingCost(energy, tariff);
  }

  /// A typed total overrides the calculation, including an explicit zero.
  SessionInput read() {
    final s = Strings.of(context);
    Decimal? number(TextEditingController field, String label, int places, String max, {bool positive = false}) {
      if (field.text.trim().isEmpty) return null;
      final value = widget.formats.read(field.text);
      if (value == null || value.scale > places || value > Decimal.parse(max) || positive && value == Decimal.zero) {
        throw FormatException('${s.chargeInvalid} $label');
      }
      return value;
    }

    final energy = number(_energy, s.chargeEnergy, 3, '999999.999', positive: true);
    final tariff = number(_tariff, s.chargeTariff, 6, '99999999.999999');
    final amount = number(_cost, s.chargeTotal, 3, '99999999999999.999') ?? _calculated;
    if (energy == null && amount == null) throw FormatException(s.chargeRequired);
    if (amount != null && widget.currency.isEmpty) throw FormatException(s.chargeNotSaved);
    final detail = Charging(
      location: _location,
      current: _current,
      energyKwh: energy?.toString(),
      tariffPerKwh: tariff?.toString(),
      powerKw: number(_power, s.chargePower, 3, '999999.999', positive: true)?.toString(),
      durationMinutes: number(_minutes, s.chargeMinutes, 0, '2147483647', positive: true)?.toBigInt().toInt(),
      batteryStart: number(_start, s.chargeStart, 0, '100')?.toBigInt().toInt(),
      batteryEnd: number(_end, s.chargeEnd, 0, '100')?.toBigInt().toInt(),
    );
    return (detail: detail, total: amount, currency: amount == null ? '' : widget.currency);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context), signal = Signal.of(context), formats = widget.formats;
    final rates = widget.history
        .where((r) => r.chargingJson != null && r.currency == widget.currency)
        .map((r) => r.session!)
        .where((session) => session.location == _location && session.tariffPerKwh != null)
        .map((session) => Decimal.parse(session.tariffPerKwh!))
        .toSet()
        .take(3);
    Widget field(String label, TextEditingController controller, {bool integer = false}) => LabelledField(
      label: label,
      controller: controller,
      keyboard: TextInputType.numberWithOptions(decimal: !integer),
      onChanged: () => setState(() {}),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.md,
      children: [
        SegmentedChoice(
          label: s.chargeLocation,
          options: {for (final place in LocationEnum.values) place: place.label(s)},
          selected: _location,
          onSelected: (location) => setState(() {
            _location = location;
            widget.capture?.put('location', location.name);
          }),
        ),
        field(s.chargeEnergy, _energy),
        field(s.inUnit(s.chargeTariff, widget.currency), _tariff),
        for (final rate in rates)
          TextButton(
            onPressed: () => setState(() => _tariff.text = formats.write(rate)),
            child: Text(
              '${s.chargeReuse} · ${formats.write(rate)} ${widget.currency}/kWh',
              style: sans(15, color: signal.action),
            ),
          ),
        field(s.inUnit(s.chargeTotal, widget.currency), _cost),
        if (_calculated case final amount?)
          Text(
            '${s.chargeCalculated} · ${formats.write(amount)} ${widget.currency}',
            style: sans(16, color: signal.action),
          ),
        Text(s.chargeFree, style: sans(14, color: signal.muted)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Space.md,
          children: [
            Expanded(child: field(s.chargePower, _power)),
            Expanded(child: field(s.chargeMinutes, _minutes, integer: true)),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Space.md,
          children: [
            Expanded(child: field(s.chargeStart, _start, integer: true)),
            Expanded(child: field(s.chargeEnd, _end, integer: true)),
          ],
        ),
        SegmentedChoice<CurrentEnum?>(
          label: s.chargeCurrent,
          options: {null: s.chargeUnknown, CurrentEnum.ac: 'AC', CurrentEnum.dc: 'DC'},
          selected: _current,
          onSelected: (current) => setState(() {
            _current = current;
            widget.capture?.put('current', current?.name);
          }),
        ),
      ],
    );
  }
}
