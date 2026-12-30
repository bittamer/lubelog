import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/l10n/units.dart';
import '../../../core/storage/local_database.dart';
import '../../statistics/domain/stats_period.dart' show CalendarDate;
import '../domain/recurrence.dart';
import 'due_text.dart';

/// A distance somebody types. It stays in the unit it was entered in, so that saving it again changes
/// nothing.
class DistanceInput {
  DistanceInput(this._mine) : formats = _mine;
  final Formats _mine;
  Formats formats;
  final text = TextEditingController();
  String? problem;

  String get unit => formats.distanceUnit;
  bool get isEmpty => text.text.trim().isEmpty;
  Decimal? get value => formats.read(text.text.trim());
  ReadingUnit get readingUnit => ReadingUnit.fromJson(unit);

  void fill(String? value, DistanceUnit? unit) {
    formats = unit == null ? _mine : Formats(_mine.language, Units(distance: unit, volume: _mine.units.volume));
    text.text = value == null ? '' : formats.write(Decimal.parse(value));
  }

  /// Checks what was typed. Empty is fine unless whoever asks says otherwise.
  bool check(Strings s, {bool positive = false}) {
    final value = this.value;
    problem = isEmpty
        ? null
        : value == null || value.scale > 1 || positive && value == Decimal.zero
        ? s.numberInvalid(formats.write(Decimal.parse('18742.5')))
        : value > Formats.largestReading
        ? s.readingTooLarge(formats.write(Formats.largestReading))
        : null;
    return problem == null;
  }

  DistanceRequest? get request => isEmpty ? null : DistanceRequest(enteredValue: '${value!}', enteredUnit: readingUnit);

  void dispose() => text.dispose();
}

/// How work repeats and how far ahead it warns, as far as the form knows. The next date and distance
/// belong to the form, because one-off work has them as well.
class RepeatDraft {
  RepeatDraft(this._formats, {Reminder? before, this.visit})
    : distance = DistanceInput(_formats),
      lastOdometer = DistanceInput(_formats),
      warnDistance = DistanceInput(_formats) {
    if (before?.repeat case final repeat?) {
      on = true;
      every.text = '${repeat.every ?? ''}';
      period = repeat.period ?? period;
      chosenFixed = repeat.fixed;
      if (repeat.distance case final distance?) {
        this.distance.fill(distance.enteredValue, DistanceUnit.values.byName(distance.enteredUnit.value));
      }
    }
    warnDays.text = '${before?.warnDays ?? ''}';
    if (before?.warnDistance case final ahead?) {
      warnDistance.fill(ahead.enteredValue, DistanceUnit.values.byName(ahead.enteredUnit.value));
    }
    // What is already scheduled stays until its owner counts anew.
    if (before != null) _fromLast = false;
    if (visit case final visit?) {
      on = true;
      _suggest(visit);
    }
    open = chosenFixed == true || warnDays.text.isNotEmpty || !warnDistance.isEmpty;
  }

  final Formats _formats;

  /// The visit this schedule starts from. Without one the last visit for the same task is suggested.
  final LocalRecord? visit;
  final every = TextEditingController(), warnDays = TextEditingController();
  final DistanceInput distance, lastOdometer, warnDistance;
  RepeatPeriod period = RepeatPeriod.month;
  bool on = false, open = false;

  /// Something to pay, and whether paying it early leaves the date alone, as with insurance.
  bool pays = false, renews = false;

  /// What its owner chose to count from. Until then renewals keep their dates.
  bool? chosenFixed;
  bool get fixed => chosenFixed ?? renews;

  /// The day the work was last done, and the visit that says so.
  String? lastDay;
  LocalRecord? _source;
  bool _lastEdited = false;
  bool? _fromLast;
  String? everyProblem, lastProblem, nextProblem, warnDaysProblem;

  /// Whether the next one counts from the last. Its owner decides, or else a known visit does.
  /// A payment says little about when the next one is due, unless the schedule starts from it.
  bool get fromLast => _fromLast ?? (_source != null && (!pays || visit != null));

  bool get byTime => every.text.trim().isNotEmpty;
  bool get byDistance => !distance.isEmpty;

  /// Look for the last time in History, unless its owner already said when that was.
  void suggest(LocalRecord? Function() find) {
    if (visit != null || _lastEdited) return;
    final found = find();
    if (found?.clientId != _source?.clientId) _suggest(found);
  }

  /// Another vehicle has another odometer and another history.
  void changeVehicle() {
    if (visit != null) return;
    _lastEdited = false;
    _suggest(null);
  }

  void _suggest(LocalRecord? found) {
    _source = found;
    lastDay = found == null ? null : isoDay(found.occurredAt.toLocal());
    lastOdometer.fill(found?.enteredValue, found?.enteredUnit);
  }

  static int? _whole(TextEditingController field, int least) {
    final value = int.tryParse(field.text.trim());
    return value != null && value >= least && value <= 999 ? value : null;
  }

  Rule? get rule {
    if (!on) return null;
    final every = _whole(this.every, 1), distance = this.distance.value;
    final far = distance != null && distance > Decimal.zero;
    if (every == null && !far) return null;
    return Rule(
      every: every,
      period: every == null ? null : period,
      distance: far ? distance : null,
      unit: far ? this.distance.formats.units.distance : null,
      fixed: fixed,
    );
  }

  /// The moment behind [lastDay]. A visit knows its own. Any other day counts to its end, so that an
  /// odometer fitted that day is the one meant.
  DateTime _lastAt(DateTime now) {
    final day = DateTime.parse(lastDay!), source = _source;
    if (source != null && isoDay(source.occurredAt.toLocal()) == lastDay) return source.occurredAt;
    final end = DateTime(day.year, day.month, day.day, 23, 59);
    return end.isAfter(now) ? now : end;
  }

  /// Whether everything here can be saved. [hasNext] says whether the form has a next date or
  /// distance that fits.
  bool check(Strings s, {required bool hasNext}) {
    final time = _whole(every, 1);
    everyProblem = !on
        ? null
        : byTime && time == null
        ? s.careWholeNumber(1)
        : !byTime && !byDistance
        ? s.careRepeatMissing
        : null;
    lastProblem = on && fromLast && lastDay == null ? s.careLastMissing : null;
    nextProblem = on && !fromLast && everyProblem == null && !hasNext ? s.careNextMissing : null;
    warnDaysProblem = warnDays.text.trim().isEmpty || _whole(warnDays, 0) != null ? null : s.careWholeNumber(0);
    final distances = [
      !on || distance.check(s, positive: true),
      !on || !fromLast || !byDistance || lastOdometer.check(s),
      warnDistance.check(s),
    ];
    if (warnDaysProblem != null || warnDistance.problem != null) open = true;
    return [everyProblem, lastProblem, nextProblem, warnDaysProblem].nonNulls.isEmpty && !distances.contains(false);
  }

  RepeatRequest? get request => !on
      ? null
      : RepeatRequest(
          every: byTime ? _whole(every, 1) : null,
          period: byTime ? period : null,
          distance: byDistance
              ? IntervalDistanceRequest(enteredValue: '${distance.value!}', enteredUnit: distance.readingUnit)
              : null,
          fixed: fixed,
        );

  LastDoneRequest? lastDone(DateTime now) => !on || !fromLast
      ? null
      : LastDoneRequest(date: lastDay!, at: _lastAt(now), odometer: byDistance ? lastOdometer.request : null);

  int? get warnDaysValue => _whole(warnDays, 0);

  void dispose() {
    every.dispose();
    warnDays.dispose();
    for (final input in [distance, lastOdometer, warnDistance]) {
      input.dispose();
    }
  }

  static const _gap = SizedBox(height: Space.lg);
  static const _numeric = TextInputType.numberWithOptions(decimal: true);

  /// How often it happens.
  List<Widget> rhythm(BuildContext context, StateSetter update) {
    final s = Strings.of(context), signal = Signal.of(context);
    return [
      SegmentedChoice(
        label: s.careHowOften,
        options: {false: s.careOnce, true: s.careRepeats},
        selected: on,
        onSelected: (repeats) => update(() => on = repeats),
      ),
      if (on) ...[
        _gap,
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: Space.sm,
          children: [
            Expanded(
              child: LabelledField(
                label: s.careByTime,
                controller: every,
                keyboard: TextInputType.number,
                onChanged: () => update(() => everyProblem = null),
              ),
            ),
            _PeriodChoice(period, onSelected: (chosen) => update(() => period = chosen)),
          ],
        ),
        FieldProblem(everyProblem),
        // Few payments follow the odometer. One that does keeps its field.
        if (!pays || byDistance) ...[
          _gap,
          LabelledField(
            label: s.careByDistance(distance.unit),
            controller: distance.text,
            keyboard: _numeric,
            problem: distance.problem,
            onChanged: () => update(() => distance.problem = everyProblem = null),
          ),
          const SizedBox(height: 10),
          Text(s.careRepeatHint, style: sans(14, color: signal.muted)),
        ],
        if (pays && renews && fixed) ...[
          const SizedBox(height: 10),
          Text(s.careRenewals, style: sans(14, color: signal.muted)),
        ],
      ],
    ];
  }

  /// When the next one is due. [known] are the fields for a date and distance its owner knows.
  List<Widget> next(
    BuildContext context,
    StateSetter update, {
    required List<Widget> known,
    required Future<void> Function() pickLast,
    required DateTime now,
  }) {
    final s = Strings.of(context), signal = Signal.of(context);
    final preview = fromLast ? _preview(s, now) : null;
    return [
      SegmentedChoice(
        label: s.careNextWhen,
        options: {true: s.careFromLast, false: s.careKnown},
        selected: fromLast,
        onSelected: (last) => update(() {
          _fromLast = last;
          nextProblem = lastProblem = null;
        }),
      ),
      if (!fromLast) ...[
        for (final field in known) ...[_gap, field],
        FieldProblem(nextProblem),
      ] else ...[
        _gap,
        DateField(
          label: s.careLastDone,
          value: lastDay == null ? null : _formats.date(lastDay!),
          problem: lastProblem,
          onPressed: pickLast,
        ),
        if (byDistance) ...[
          _gap,
          LabelledField(
            label: s.careLastOdometer(lastOdometer.unit),
            controller: lastOdometer.text,
            keyboard: _numeric,
            problem: lastOdometer.problem,
            onChanged: () => update(() {
              _lastEdited = true;
              lastOdometer.problem = null;
            }),
          ),
        ],
        if (_source != null && !_lastEdited) ...[
          const SizedBox(height: 10),
          Text(
            pays ? s.careFromPayment(_formats.date(lastDay!)) : s.careFromVisit(_formats.date(lastDay!)),
            style: sans(14, color: signal.muted),
          ),
        ],
        if (preview != null) ...[const SizedBox(height: 14), _Preview(preview)],
        if (lastDay != null && byDistance && lastOdometer.isEmpty) ...[
          const SizedBox(height: 10),
          Text(s.careAwaits, style: sans(14, color: signal.muted)),
        ],
      ],
    ];
  }

  void chooseLast(DateTime day) {
    _lastEdited = true;
    lastDay = isoDay(day);
    lastProblem = null;
  }

  /// What the server will make of it, by the same rule.
  String? _preview(Strings s, DateTime now) {
    final rule = this.rule, last = lastDay, value = lastOdometer.value;
    if (rule == null || last == null) return null;
    final date = rule.nextDate(CalendarDate.parse(last));
    final mark = rule.nextMark(value == null ? null : Mark(value, lastOdometer.formats.units.distance, _lastAt(now)));
    return eitherText(
      mark == null ? null : distanceText('${mark.value}', ReadingUnit.fromJson(mark.unit.name), _formats),
      date == null ? null : _formats.date(date.iso),
      s,
    );
  }

  /// What few people change.
  List<Widget> more(BuildContext context, StateSetter update) {
    final s = Strings.of(context), signal = Signal.of(context);
    return [
      Disclosure(
        title: s.careMore,
        hint: on ? s.careMoreHint : s.careWarnMoreHint,
        open: open,
        onPressed: () => update(() => open = !open),
      ),
      if (open) ...[
        if (on) ...[
          const SizedBox(height: Space.md),
          SegmentedChoice(
            label: s.careBasis,
            options: {false: s.careBasisDone, true: s.careBasisDue},
            selected: fixed,
            onSelected: (due) => update(() => chosenFixed = due),
          ),
          const SizedBox(height: 10),
          Text(s.careBasisHint, style: sans(14, color: signal.muted)),
        ],
        _gap,
        LabelledField(
          label: s.careWarnDays,
          controller: warnDays,
          keyboard: TextInputType.number,
          problem: warnDaysProblem,
          onChanged: () => update(() => warnDaysProblem = null),
        ),
        if (!pays || byDistance || !warnDistance.isEmpty) ...[
          _gap,
          LabelledField(
            label: s.careWarnDistance(warnDistance.unit),
            controller: warnDistance.text,
            keyboard: _numeric,
            textInputAction: TextInputAction.done,
            problem: warnDistance.problem,
            onChanged: () => update(() => warnDistance.problem = null),
          ),
        ],
        if (!on || rule != null) ...[
          const SizedBox(height: 10),
          Text(s.careWarnHint(automaticWarning(rule, s, _formats)), style: sans(14, color: signal.muted)),
        ],
      ],
    ];
  }
}

/// Days, weeks, months or years, beside the number of them.
class _PeriodChoice extends StatelessWidget {
  const _PeriodChoice(this.period, {required this.onSelected});
  final RepeatPeriod period;
  final ValueChanged<RepeatPeriod> onSelected;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context), signal = Signal.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: signal.panel,
        borderRadius: Radii.control,
        border: Border.all(color: signal.muted),
      ),
      child: Semantics(
        label: s.carePeriod,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<RepeatPeriod>(
            value: period,
            itemHeight: 52,
            borderRadius: Radii.control,
            padding: const EdgeInsets.symmetric(horizontal: Space.md),
            dropdownColor: signal.panel,
            style: sans(17, height: 1.25, color: signal.ink),
            icon: Padding(
              padding: const EdgeInsets.only(left: Space.sm),
              child: SignalIcon(SignalIcons.down, size: 20, color: signal.action),
            ),
            items: [
              for (final (value, text) in [
                (RepeatPeriod.day, s.careUnitDays),
                (RepeatPeriod.week, s.careUnitWeeks),
                (RepeatPeriod.month, s.careUnitMonths),
                (RepeatPeriod.year, s.careUnitYears),
              ])
                DropdownMenuItem(value: value, child: Text(text)),
            ],
            onChanged: (chosen) => onSelected(chosen!),
          ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Well(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 11),
        child: MergeSemantics(
          child: Row(
            spacing: Space.md,
            children: [
              SignalIcon(SignalIcons.date, color: signal.action),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Strings.of(context).careNext, style: sans(13, color: signal.muted)),
                    Text(
                      text,
                      style: sans(16, weight: FontWeight.w600, height: 1.25, color: signal.ink),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
