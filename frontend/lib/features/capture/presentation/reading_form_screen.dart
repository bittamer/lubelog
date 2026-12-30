import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/form_frame.dart';
import '../../../app/installation.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/clock.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/l10n/units.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../attachments/domain/attachments.dart';
import '../../attachments/presentation/add_files.dart';
import '../../attachments/presentation/file_row.dart';
import '../../care/domain/recurrence.dart';
import '../../care/presentation/completion_fields.dart';
import '../../garage/data/garage_repository.dart';
import '../../history/domain/corrections.dart';
import '../../history/domain/related_record.dart';
import '../../history/domain/timeline.dart';
import '../../history/domain/vehicle_distance.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import '../domain/maintenance.dart';
import 'capture_draft.dart';
import 'charging_fields.dart';
import 'fuel_fields.dart';
import 'maintenance_fields.dart';
import 'reading_field.dart';
import 'saved_notice.dart';
import 'target_vehicle.dart';

/// Capture a reading on its own or as part of a maintenance visit.
class ReadingFormScreen extends ConsumerWidget {
  const ReadingFormScreen({
    super.key,
    required this.state,
    this.edit,
    this.charging = false,
    this.fuel = false,
    this.maintenance = false,
    this.note = false,
  });
  final RecordEdit? edit;
  final GoRouterState state;
  final bool charging;
  final bool fuel;
  final bool maintenance;
  final bool note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The router is already on its way to the sign-in screen.
    if (ref.watch(accountIdProvider) == null) return ColoredBox(color: Signal.of(context).surface);
    final strings = Strings.of(context);
    final active = ref
        .watch(vehiclesProvider)
        .where((v) => (!fuel || v.powertrain.takesFuel) && (!charging || v.powertrain.plugsIn))
        .toList();
    if (edit != null || active.isNotEmpty) {
      Widget form(CaptureDraft? capture) => _ReadingForm(
        capture: capture,
        edit: edit,
        state: state,
        charging: charging,
        fuel: fuel,
        maintenance: maintenance,
        note: note,
      );
      if (edit != null) return form(null);
      final account = ref.watch(accountIdProvider)!;
      final garage = ref.watch(personalGarageProvider(account)).value;
      if (garage == null) return const SizedBox.shrink();
      final type = note
          ? RecordType.note
          : charging
          ? RecordType.charging
          : fuel
          ? RecordType.fuel
          : maintenance
          ? RecordType.maintenance
          : RecordType.reading;
      return CaptureHost(
        key: ValueKey((account, garage.id, type)),
        account: account,
        active: active,
        type: type,
        currency: garage.currency,
        target: state.uri.queryParameters['vehicle'],
        resumed: state.uri.queryParameters.containsKey('resumed'),
        builder: form,
      );
    }
    return FormFrame(
      title: note
          ? strings.note
          : charging
          ? strings.logCharging
          : fuel
          ? strings.logFuel
          : maintenance
          ? strings.maintenance
          : strings.odometerReading,
      onClose: () => closeForm(context, state, beneathSheet(state)),
      children: [
        if (!ref.watch(vehicleListProvider).hasValue)
          const VehiclesNotReady()
        else ...[
          Text(
            charging
                ? strings.chargeVehicle
                : fuel
                ? strings.fuelUnavailable
                : strings.addNeedsVehicle,
            style: sans(15, color: Signal.of(context).muted),
          ),
          const SizedBox(height: Space.lg),
          ActionButton(
            label: strings.addVehicle,
            onPressed: () => Router.neglect(context, () => context.go(Routes.newVehicle)),
          ),
        ],
      ],
    );
  }
}

typedef _Problem = String Function(Strings strings, Formats formats);

class _ReadingForm extends ConsumerStatefulWidget {
  final CaptureDraft? capture;
  const _ReadingForm({
    required this.capture,
    required this.edit,
    required this.state,
    required this.charging,
    required this.fuel,
    required this.maintenance,
    required this.note,
  });
  final RecordEdit? edit;
  final GoRouterState state;
  final bool charging;
  final bool fuel;
  final bool maintenance;
  final bool note;

  @override
  ConsumerState<_ReadingForm> createState() => _ReadingFormState();
}

class _ReadingFormState extends ConsumerState<_ReadingForm> {
  final _charging = GlobalKey<ChargingFieldsState>();
  late final _fuel = widget.fuel ? FuelDraft() : null;
  String? _previousCurrency;
  // Keep an amount in the currency in which it was entered, unless correcting a
  // refused record after the garage currency changed.
  late String? _currency = _initialCurrency();
  late final _visit = widget.maintenance
      ? VisitDraft(_currency ?? ref.read(personalGarageProvider(ref.read(accountIdProvider)!)).requireValue.currency)
      : null;

  String? _initialCurrency() {
    final edit = widget.edit;
    if (edit == null) return null;
    final initial = edit.initial.currency;
    if (edit.original.syncStatus == SyncStatus.failed) {
      final garageCurrency = ref.read(personalGarageProvider(ref.read(accountIdProvider)!)).value?.currency;
      if (garageCurrency != null && garageCurrency.isNotEmpty && initial.isNotEmpty && initial != garageCurrency) {
        _previousCurrency = initial;
        return garageCurrency;
      }
    }
    return initial.isNotEmpty ? initial : null;
  }

  final _value = TextEditingController(), _note = TextEditingController();
  final _oldEnd = TextEditingController(), _rollsOverAt = TextEditingController();
  String? _related;
  final _tags = TextEditingController();
  final _warning = GlobalKey();

  /// Kept across failed saves, so trying again can never add a second reading.
  late final _clientId = widget.edit?.original.clientId ?? widget.capture!.clientId;
  late final _formats = widget.edit?.formats(ref.read(formatsProvider)) ?? widget.capture!.formats;
  late DateTime _at = widget.capture?.at ?? _now();

  /// Fixed when the form opens. A change elsewhere must not move the reading to another vehicle.
  late String? _vehicleId = widget.capture?.vehicle.id;
  late bool _picking = _vehicleId == null;
  MeterChange _change = MeterChange.none;
  bool _busy = false;
  _Problem? _valueProblem, _endProblem, _timeProblem, _message;

  /// What an earlier or later reading says against this one. Saving again while it shows confirms it.
  Contradiction? _contradiction;

  /// Runs while a second tap could still belong to the one that brought the warning up.
  Timer? _settling;
  List<NewFile> _files = const [];

  /// Whether to go on to a schedule for this work once the visit is saved.
  late bool _scheduleNext = widget.capture?.values['schedule'] == true;

  /// The reminders this visit completes.
  late final _completion = CompletionDraft(capture: widget.capture, edit: widget.edit);

  /// Where the page that shows a file finds the ones that are only in this form.
  late final Map<String, NewFile> _shown = ref.read(unsavedFilesProvider);

  DateTime _now() => ref.read(clockProvider)();

  @override
  void initState() {
    super.initState();
    if (widget.edit case final edit?) {
      final row = edit.initial, formats = _formats;
      _vehicleId = row.vehicleId;
      _at = row.occurredAt.toLocal();
      _note.text = row.notes;
      _tags.text = row.note?.tags?.join(', ') ?? '';
      _related = row.note?.relatedId;
      _value.text = editNumber(formats, row.enteredValue);
      _change = row.meterChange;
      if (_change == MeterChange.replacement) _oldEnd.text = editNumber(formats, row.meterEnd);
      if (_change == MeterChange.rollover) _rollsOverAt.text = editNumber(formats, row.meterEnd);
      _visit?.restore(edit, formats);
      _fuel?.restore(row.fuel!, row.totalAmount, formats);
    }
    if (widget.capture case final draft?) {
      _currency = draft.currency;
      draft.bind({'reading': _value, 'notes': _note, 'tags': _tags, 'oldEnd': _oldEnd, 'rollover': _rollsOverAt});
      _related = draft.values['related'] as String?;
      if (draft.values['change'] case final String change) _change = MeterChange.values.byName(change);
      _files = draft.files;
      for (final file in _files) {
        _shown[file.clientId] = file;
      }
      _visit?.bind(draft);
      _fuel?.bind(draft);
    }
    // Opened by its address, the form is alone. No page underneath has fetched the readings that
    // this one is compared with.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      if (openedFrom(widget.state) != null) return;
      if (ref.read(accountIdProvider) case final account?) unawaited(ref.read(syncProvider(account).notifier).sync());
    });
  }

  @override
  void dispose() {
    _fuel?.dispose();
    _visit?.dispose();
    _settling?.cancel();
    _oldEnd.dispose();
    _rollsOverAt.dispose();
    _value.dispose();
    _note.dispose();
    _tags.dispose();
    for (final file in _files) {
      _shown.remove(file.clientId);
    }
    super.dispose();
  }

  void _close() => closeForm(context, widget.state, beneathSheet(widget.state));

  void _attach(List<NewFile> files) => setState(() {
    _files = [..._files, ...files];
    widget.capture?.attach(_files);
    _shown.addAll({for (final file in files) file.clientId: file});
  });

  void _detach(NewFile file) => setState(() {
    _files = [..._files.where((other) => other != file)];
    _shown.remove(file.clientId);
    widget.capture?.attach(_files);
  });

  Future<void> _save(Vehicle? vehicle) async {
    if (widget.capture?.saving == true || _busy || (_settling?.isActive ?? false)) return;
    final formats = _formats;
    final visit = _visit;
    final labels = _tags.text.split(',').map((tag) => tag.trim()).where((tag) => tag.isNotEmpty).toSet().toList();
    if (widget.note) {
      if (_note.text.trim().isEmpty) return setState(() => _message = (strings, _) => strings.noteMissing);
      if (_note.text.trim().runes.length > 5000 || labels.any((tag) => tag.runes.length > 100)) {
        return setState(() => _message = (strings, _) => strings.noteLength);
      }
    }
    final problem =
        _fuel?.problem(Strings.of(context), formats) ?? visit?.problem(Strings.of(context), formats, _note.text);
    if (problem != null) {
      return setState(() {
        visit?.open = true;
        _message = (_, _) => problem;
      });
    }
    SessionInput? session;
    if (widget.charging) {
      try {
        session = _charging.currentState!.read();
      } on FormatException catch (error) {
        return setState(() => _message = (_, _) => error.message);
      }
    }
    final value = formats.read(_value.text);
    final end = switch (_change) {
      MeterChange.none => null,
      MeterChange.replacement => formats.read(_oldEnd.text),
      MeterChange.rollover => formats.read(_rollsOverAt.text),
    };
    setState(() {
      _message = null;
      _picking = vehicle == null;
      _valueProblem = _value.text.trim().isEmpty
          ? widget.note || visit != null || widget.fuel || widget.charging
                ? null
                : (strings, _) => strings.readingMissing
          : _check(value, Formats.largestReading);
      _endProblem = _checkEnd(value, end);
      _timeProblem = _at.isAfter(_now()) ? (strings, _) => strings.inFuture : null;
    });
    if (vehicle == null) return;
    if (_valueProblem != null || _endProblem != null || _timeProblem != null) return;
    final amounts = _fuel?.amounts(formats);
    final completing = visit == null ? null : _completing(vehicle.id);
    final completes = completing == null ? const <CompletionChoice>[] : _completion.read(ref, completing);
    final entry = NewRecord(
      note: widget.note ? Note(tags: labels, relatedId: _related) : null,
      charging: session?.detail,
      fuel: _fuel?.detail(formats, amounts!),
      maintenance: visit?.detail(formats),
      completes: completing == null ? null : CompletionDraft.result(completing, completes),
      description: visit?.work.text.trim() ?? '',
      totalAmount: visit == null ? session?.total ?? amounts?.total : formats.read(visit.total.text),
      currency: amounts?.total == null ? session?.currency ?? visit?.amountCurrency ?? '' : _currency!,
      clientId: _clientId,
      garageId: vehicle.garageId,
      vehicleId: vehicle.id,
      occurredAt: _at,
      value: value,
      unit: value == null ? null : formats.units.distance,
      km: value == null ? null : formats.readingToKm(value),
      change: _change,
      end: end,
      notes: _note.text.trim(),
    );
    if (value != null && _contradiction == null) {
      final found = distanceForEdit(ref, vehicle.id, widget.edit).contradiction(_observe(entry));
      if (found != null) return _warn(found);
    }
    if (completing != null) {
      final question = _completion.question(completing, completes, _now(), Strings.of(context), formats);
      if (question != null && question != _completion.asked) {
        _settling = Timer(kDoubleTapTimeout, () {});
        return setState(() => _completion.asked = question);
      }
      _completion.asked = question;
    }
    setState(() => _busy = true);
    widget.capture?.saving = true;

    // Leaving the form must not stop what follows a save.
    final account = ref.read(accountIdProvider)!;
    final store = ref.read(attachmentStoreProvider(account));
    final files = _files;
    final sync = ref.read(syncProvider(account).notifier);
    final messenger = ScaffoldMessenger.of(context);
    final created = widget.edit == null;
    final fileIds = {for (final file in files) file.clientId};
    final String savedAs;
    try {
      savedAs =
          await (widget.edit?.save(ref, entry) ?? store.addRecord(entry, files, draftId: widget.capture?.completedId));
    } on Object catch (error) {
      if (!mounted) return;
      return setState(() {
        _busy = false;
        widget.capture?.saving = false;
        _message = widget.edit != null
            ? (strings, _) => changeProblem(error, strings)
            : error is StorageUnavailable
            ? (strings, _) => strings.storageUnavailable
            : error is OtherAppVersion
            ? (strings, _) => strings.notSavedVersion
            : (strings, _) => visit != null || widget.note
                  ? strings.visitFailed
                  : widget.charging
                  ? strings.chargeNotSaved
                  : files.isEmpty
                  ? strings.notSavedHere
                  : strings.notSavedWithFiles;
      });
    }
    // It is in storage. Nothing below may claim otherwise.
    rememberVehicle(account, vehicle.id);
    final next = created && visit != null && _scheduleNext && !completes.any((one) => one.chosen && one.next != null);
    if (messenger.mounted) {
      confirmSaved(messenger, account, savedAs, created ? entry : null, fileIds);
    }
    if (created) unawaited(sync.sync(pull: false));
    if (!mounted) return;
    if (!next) return _close();
    // In place of this form, so that Back leads to the page before it.
    final address = Routes.newReminder(beneathSheet(widget.state), visit: savedAs, logged: true);
    Router.neglect(context, () => context.go(address, extra: widget.state.extra));
  }

  /// What the form says about this visit, for the reminders it can complete.
  CompletingEntry _completing(String vehicleId) {
    final value = _formats.read(_value.text), unit = _formats.units.distance;
    final sound = value != null && value.scale <= 1 && value <= Formats.largestReading;
    return CompletingEntry(
      vehicleId: vehicleId,
      at: _at,
      tasks: _visit!.tasks,
      mark: sound ? Mark(value, unit, _at.toUtc()) : null,
      reading: sound ? Observation(id: _clientId, at: _at.toUtc(), value: value, unit: unit) : null,
    );
  }

  static Observation _observe(NewRecord reading) => Observation(
    id: reading.clientId,
    at: reading.occurredAt,
    value: reading.value!,
    unit: reading.unit!,
    change: reading.change,
    end: reading.end,
  );

  void _warn(Contradiction found) {
    _settling = Timer(kDoubleTapTimeout, () {});
    setState(() => _contradiction = found);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_warning.currentContext case final warning?) unawaited(Scrollable.ensureVisible(warning, alignment: .5));
    });
  }

  /// A changed entry answers for itself again.
  void _edited() {
    _forgetQuestion();
    if (_valueProblem == null && _endProblem == null && _contradiction == null) return;
    setState(() => _valueProblem = _endProblem = _contradiction = null);
  }

  void _forgetQuestion() {
    if (_completion.asked != null) setState(() => _completion.asked = null);
  }

  void _choose(MeterChange change, Vehicle? vehicle) => setState(() {
    _change = change;
    widget.capture?.put('change', change.name);
    _endProblem = _contradiction = null;
    if (change == MeterChange.rollover && _rollsOverAt.text.isEmpty) {
      _rollsOverAt.text = _formats.write(_likelyRollover(vehicle));
    }
  });

  /// The first round number above what the odometer showed before, and at least five digits' worth.
  Decimal _likelyRollover(Vehicle? vehicle) {
    var likely = Decimal.fromInt(100000);
    if (vehicle == null) return likely;
    final added = Observation(id: _clientId, at: _at, value: Decimal.zero, unit: DistanceUnit.km);
    final before = ref.read(vehicleDistanceProvider(vehicle.id)).previous(added)?.km ?? Decimal.zero;
    final unit = _formats.units.distance;
    while (likely < Formats.largestRollover && unit.toKm(likely) <= before) {
      likely = likely.shift(1);
    }
    return likely;
  }

  _Problem? _checkEnd(Decimal? value, Decimal? end) {
    final rollover = _change == MeterChange.rollover;
    final typed = rollover ? _rollsOverAt.text : _oldEnd.text;
    if (_change == MeterChange.none || !rollover && typed.trim().isEmpty) return null;
    if (typed.trim().isEmpty) return (strings, _) => strings.rollsOverMissing;
    final problem = _check(end, rollover ? Formats.largestRollover : Formats.largestReading);
    if (problem != null || !rollover || value == null || end! > value) return problem;
    return (strings, _) => strings.rollsOverLow;
  }

  _Problem? _check(Decimal? value, Decimal largest) {
    if (value == null || value.scale > 1) {
      return (strings, formats) => strings.numberInvalid(formats.write(Decimal.parse('18742.5')));
    }
    if (value > largest) {
      return (strings, formats) => strings.readingTooLarge(formats.write(largest));
    }
    return null;
  }

  Future<void> _pickTime() async {
    final day = await showDatePicker(context: context, initialDate: _at, firstDate: DateTime(1885), lastDate: _now());
    if (day == null || !mounted) return;
    if (_visit != null) {
      _setTime(day, TimeOfDay.fromDateTime(_at));
      return;
    }
    await _exactTime(day);
  }

  Future<void> _exactTime(DateTime day) async {
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (time == null || !mounted) return;
    _setTime(day, time);
  }

  void _setTime(DateTime day, TimeOfDay time) {
    setState(() {
      _at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      widget.capture?.put('at', _at.toUtc().toIso8601String());
      _timeProblem = _at.isAfter(_now()) ? (strings, _) => strings.inFuture : null;
      _contradiction = null;
      _completion.asked = null;
    });
  }

  String _explain(Contradiction found, Strings strings, Formats formats) {
    final shown = formats.travelled(found.neighbour.km), moment = formats.moment(found.neighbour.at);
    if (!found.below) return strings.readingAbove(shown, moment);
    if (widget.note || _visit != null) return strings.visitBelow(shown, moment);
    return _change == MeterChange.none ? strings.readingBelow(shown, moment) : strings.changeBelow(shown, moment);
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final formats = _formats;
    final active = ref
        .watch(vehiclesProvider)
        .where((v) => (!widget.fuel || v.powertrain.takesFuel) && (!widget.charging || v.powertrain.plugsIn))
        .toList();
    final vehicle = active.where((vehicle) => vehicle.id == _vehicleId).firstOrNull;
    final fuel = _fuel;
    final recent = <Fuel>[];
    if (fuel != null) {
      final account = ref.watch(accountIdProvider)!;
      final garage = ref.watch(personalGarageProvider(account)).value;
      _currency ??= garage?.currency;
      if (vehicle != null) {
        for (final row in ref.watch(timelineProvider).value ?? const <LocalRecord>[]) {
          if (row.vehicleId == vehicle.id && (row.currency.isEmpty || row.currency == _currency)) {
            if (row.fuel case final detail?) recent.add(detail);
          }
        }
        fuel.suggestGrade(vehicle.id, recent);
      }
    }
    final canChangeVehicle = widget.edit == null || widget.edit!.original.syncStatus == SyncStatus.failed;
    final picking = canChangeVehicle && (_picking || vehicle == null);
    // Say so before anything is typed. A failed save has its own message.
    final unavailable = ref.watch(timelineProvider).error is StorageUnavailable;
    // The page underneath is asleep, and with it everything only it uses.
    if (ref.watch(accountIdProvider) case final account?) ref.watch(syncProvider(account).select((_) => null));
    if (vehicle != null) ref.watch(vehicleDistanceProvider(vehicle.id).select((_) => null));
    final message =
        _message?.call(strings, formats) ??
        (unavailable
            ? strings.storageUnavailable
            : widget.capture?.failed == true
            ? strings.draftFailed
            : null);
    const gap = SizedBox(height: Space.lg);
    final visit = _visit;
    final choices = <String, LocalRecord>{
      if (widget.note && vehicle != null)
        for (final row in ref.watch(timelineProvider).value ?? const <LocalRecord>[])
          if (row.clientId != widget.edit?.original.clientId &&
              row.vehicleId == vehicle.id &&
              row.garageId == vehicle.garageId &&
              row.serverId != null &&
              row.syncStatus == SyncStatus.synced)
            row.serverId!: row,
    };
    final saveLabel = widget.edit != null
        ? strings.saveChanges
        : widget.note
        ? strings.saveNote
        : widget.charging
        ? strings.saveCharging
        : widget.fuel
        ? strings.saveFuel
        : visit == null
        ? strings.saveReading
        : strings.visitSave;
    final notes = LabelledField(
      label: widget.note ? strings.observationText : strings.noteOptional,
      controller: _note,
      lines: 3,
      capitalization: TextCapitalization.sentences,
    );
    return FormFrame(
      title: widget.edit != null
          ? strings.editRecord
          : widget.note
          ? strings.note
          : widget.charging
          ? strings.logCharging
          : widget.fuel
          ? strings.logFuel
          : visit != null
          ? strings.maintenance
          : strings.odometerReading,
      onClose: _close,
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null)
            Notice(message, tone: NoticeTone.problem)
          else if (_completion.asked case final question?)
            Notice(question, tone: NoticeTone.warning),
          if (message != null || _completion.asked != null) const SizedBox(height: 10),
          ActionButton(
            label: _busy
                ? strings.saving
                : _completion.asked != null
                ? strings.careConfirmSave
                : _contradiction == null
                ? saveLabel
                : strings.saveAnyway,
            onPressed: _busy || widget.fuel && (_currency == null || vehicle == null) ? null : () => _save(vehicle),
          ),
        ],
      ),
      children: [
        if (widget.capture case final CaptureDraft capture when capture.restored) ResumeNotice(capture),
        if (widget.edit?.draft != null) Notice(strings.reviewNotice, tone: NoticeTone.warning),
        if (_previousCurrency case final previous? when _currency != null && _currency != previous) ...[
          Notice(strings.currencyUpdatedNotice(previous, _currency!), tone: NoticeTone.warning),
          const SizedBox(height: Space.sm),
        ],
        if (vehicle != null)
          TargetVehicle(
            vehicle,
            open: canChangeVehicle && active.length > 1 ? picking : null,
            onPressed: () => setState(() => _picking = !_picking),
          )
        else
          FieldProblem(strings.vehicleMissing),
        if (picking) ...[
          const SizedBox(height: Space.md),
          for (final other in active)
            VehicleRow(
              other,
              selected: other.id == _vehicleId,
              trailing: other.id == _vehicleId ? SignalIcons.check : null,
              onPressed: () => setState(() {
                if (_busy) return;
                if (widget.capture != null) {
                  widget.capture!.changeVehicle(other);
                } else {
                  if (_vehicleId != other.id) _related = null;
                  _vehicleId = other.id;
                }
                _picking = false;
                _contradiction = null;
              }),
            ),
        ],
        gap,
        if (widget.note) ...[
          notes,
          gap,
          LabelledField(
            label: strings.inUnit(strings.visitReading, formats.distanceUnit),
            controller: _value,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            problem: _valueProblem?.call(strings, formats),
            onChanged: _edited,
          ),
        ] else if (widget.charging) ...[
          ChargingFields(
            key: _charging,
            capture: widget.capture,
            initial: widget.edit?.initial,
            formats: formats,
            currency:
                _currency ?? ref.watch(personalGarageProvider(ref.watch(accountIdProvider)!)).value?.currency ?? '',
            history: ref.watch(timelineProvider).value ?? const [],
          ),
          gap,
          LabelledField(
            label: strings.inUnit(strings.chargeOdometer, formats.distanceUnit),
            controller: _value,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            problem: _valueProblem?.call(strings, formats),
            onChanged: _edited,
          ),
        ] else if (fuel != null) ...[
          if (_currency != null) FuelFields(fuel, recent, _currency!, formats),
          gap,
          LabelledField(
            label: strings.inUnit(strings.fuelReading, formats.distanceUnit),
            controller: _value,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            problem: _valueProblem?.call(strings, formats),
            onChanged: _edited,
          ),
        ] else if (visit != null) ...[
          ...visit.primary(
            context,
            vehicle == null ? [] : visitSuggestions(vehicle, ref.watch(timelineProvider).value ?? [], strings).toList(),
            setState,
          ),
          LabelledField(
            label: strings.inUnit(strings.visitReading, formats.distanceUnit),
            controller: _value,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            problem: _valueProblem?.call(strings, formats),
            onChanged: _edited,
          ),
        ] else
          ReadingField(
            label: _change == MeterChange.replacement ? strings.readingNew : strings.reading,
            unit: formats.distanceUnit,
            controller: _value,
            problem: _valueProblem?.call(strings, formats),
            onChanged: _edited,
            onSubmitted: () => _save(vehicle),
          ),
        if (_contradiction case final found?) ...[
          const SizedBox(height: 10),
          Notice(key: _warning, _explain(found, strings, formats), tone: NoticeTone.warning),
        ],
        gap,
        DateField(
          label: visit == null ? strings.dateAndTime : strings.visitDate,
          value: visit == null ? formats.moment(_at) : formats.date(isoDay(_at)),
          problem: _timeProblem?.call(strings, formats),
          onPressed: _pickTime,
        ),
        gap,
        if (visit != null && vehicle != null)
          CompletionFields(
            _completion,
            entry: () => _completing(vehicle.id),
            typing: [...visit.typing, _value],
            enabled: !_busy,
            onChanged: () => setState(() {}),
            // A schedule that goes on needs no new one.
            otherwise: widget.edit != null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: Space.lg),
                    child: TickRow(
                      label: strings.careVisitNext,
                      hint: strings.careVisitNextHint,
                      value: _scheduleNext,
                      onChanged: _busy
                          ? null
                          : (on) => setState(() {
                              _scheduleNext = on;
                              widget.capture?.put('schedule', on);
                            }),
                    ),
                  ),
          ),
        if (widget.note) ...[
          LabelledField(label: strings.visitTags, controller: _tags),
          gap,
          if (choices.isNotEmpty || _related != null) ...[
            Text(strings.relatedOptional, style: sans(15, color: Signal.of(context).ink)),
            DropdownButton<String>(
              isExpanded: true,
              itemHeight: null,
              value: _related ?? '',
              dropdownColor: Signal.of(context).panel,
              style: sans(16, color: Signal.of(context).ink),
              items: [
                DropdownMenuItem(value: '', child: Text(strings.noLink)),
                if (_related != null && !choices.containsKey(_related))
                  DropdownMenuItem(value: _related, enabled: false, child: Text(strings.recordGone)),
                for (final entry in choices.entries)
                  DropdownMenuItem(
                    value: entry.key,
                    child: Text(
                      relatedLabel(entry.value, strings, formats),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() {
                _related = id == '' ? null : id;
                widget.capture?.put('related', _related);
              }),
            ),
            gap,
          ],
        ] else if (visit == null) ...[
          if (!widget.charging) ...[
            if (fuel != null)
              FuelOptions(fuel, recent)
            else
              SegmentedChoice(
                label: strings.meterQuestion,
                options: {
                  MeterChange.none: strings.meterSame,
                  MeterChange.replacement: strings.meterReplaced,
                  MeterChange.rollover: strings.meterRolledOver,
                },
                selected: _change,
                onSelected: (change) => _choose(change, vehicle),
              ),
            if (_change != MeterChange.none) ...[
              gap,
              LabelledField(
                key: ValueKey(_change),
                label: _change == MeterChange.replacement
                    ? strings.oldEnd(formats.distanceUnit)
                    : strings.rollsOverAt(formats.distanceUnit),
                controller: _change == MeterChange.replacement ? _oldEnd : _rollsOverAt,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                problem: _endProblem?.call(strings, formats),
                onChanged: _edited,
              ),
              const SizedBox(height: 6),
              Text(
                _change == MeterChange.replacement ? strings.oldEndHelp : strings.rollsOverHelp,
                style: sans(13, color: Signal.of(context).muted),
              ),
            ],
            gap,
          ],
          notes,
          gap,
        ],
        if (widget.edit == null) ...[
          Text(
            strings.filesOptional,
            style: sans(15, weight: FontWeight.w500, color: Signal.of(context).ink),
          ),
          const SizedBox(height: Space.xs),
          Text(
            strings.filesHint(ref.watch(installationProvider).attachmentMaxMb),
            style: sans(14, color: Signal.of(context).muted),
          ),
          const SizedBox(height: 10),
          FileRows(
            rows: [
              for (final file in _files)
                FileRow(
                  key: ValueKey(file.clientId),
                  name: file.name,
                  kind: file.kind,
                  size: file.bytes.length,
                  photo: file.kind == AttachmentKind.image ? file.bytes : null,
                  onOpen: () => openFile(context, file.clientId, widget.state.uri.path),
                  onRemove: _busy ? null : () => _detach(file),
                ),
            ],
          ),
          AddFiles(onPicked: _busy ? null : _attach),
        ],
        if (visit != null)
          ...visit.extra(
            strings,
            setState,
            DateField(
              label: strings.visitTime,
              value: TimeOfDay.fromDateTime(_at).format(context),
              onPressed: () => _exactTime(_at),
            ),
            notes,
          ),
      ],
    );
  }
}
