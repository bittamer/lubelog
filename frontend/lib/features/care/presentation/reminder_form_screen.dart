import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/form_frame.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/clock.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/l10n/units.dart';
import '../../../core/storage/local_database.dart';
import '../../capture/presentation/target_vehicle.dart';
import '../../history/domain/timeline.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import '../domain/reminders.dart';

/// Adds a reminder, from a note if the address names one, or changes the one the address names.
class ReminderFormScreen extends ConsumerWidget {
  const ReminderFormScreen({super.key, required this.state});
  final GoRouterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(accountIdProvider) == null) return ColoredBox(color: Signal.of(context).surface);
    final s = Strings.of(context);
    final query = state.uri.queryParameters;
    final active = ref.watch(vehiclesProvider);
    final items = ref.watch(careProvider);
    final reminders = ref.watch(reminderListProvider);
    final timeline = ref.watch(timelineProvider);
    // The form keeps the version it opened with, even when a sync brings another one.
    if (query['reminder'] case final id?) {
      return _Pinned(
        found: items?.where((item) => item.reminder.id == id).firstOrNull,
        builder: (item) =>
            _ReminderForm(state: state, item: item, vehicle: item.vehicle, onlyDue: query['only'] == 'due'),
        otherwise: _frame(context, s.careEdit, [
          if (items != null)
            Notice(s.careGone, tone: NoticeTone.information)
          else if (reminders.hasError)
            Notice(s.careNotHere, tone: NoticeTone.problem)
          else
            Text(s.careOpening, style: sans(15, color: Signal.of(context).muted)),
        ]),
      );
    }
    if (active.isEmpty) {
      return _frame(context, s.careReminder, [
        if (!ref.watch(vehicleListProvider).hasValue)
          const VehiclesNotReady()
        else ...[
          Text(s.addNeedsVehicle, style: sans(15, color: Signal.of(context).muted)),
          const SizedBox(height: Space.lg),
          ActionButton(
            label: s.addVehicle,
            onPressed: () => Router.neglect(context, () => context.go(Routes.newVehicle)),
          ),
        ],
      ]);
    }
    final noteId = query['note'];
    if (noteId != null && timeline.isLoading) {
      return _frame(context, s.careReminder, [
        Text(s.openingRecords, style: sans(15, color: Signal.of(context).muted)),
      ]);
    }
    final note = timeline.value?.where((record) => record.clientId == noteId && record.noteJson != null).firstOrNull;
    final chosen = ref.watch(chosenVehicleProvider);
    final fixed = active.where((vehicle) => vehicle.id == note?.vehicleId).firstOrNull ?? chosen;
    return _ReminderForm(
      state: state,
      note: note,
      vehicle: fixed ?? lastUsedVehicle(ref.watch(accountIdProvider), active)!,
      canPick: fixed == null && active.length > 1,
    );
  }

  Widget _frame(BuildContext context, String title, List<Widget> children) =>
      FormFrame(title: title, onClose: () => closeForm(context, state, beneathSheet(state)), children: children);
}

class _Pinned extends StatefulWidget {
  const _Pinned({required this.found, required this.builder, required this.otherwise});
  final CareItem? found;
  final Widget Function(CareItem item) builder;
  final Widget otherwise;

  @override
  State<_Pinned> createState() => _PinnedState();
}

class _PinnedState extends State<_Pinned> {
  CareItem? _item;

  @override
  Widget build(BuildContext context) => switch (_item ??= widget.found) {
    final item? => widget.builder(item),
    null => widget.otherwise,
  };
}

class _ReminderForm extends ConsumerStatefulWidget {
  const _ReminderForm({
    required this.state,
    required this.vehicle,
    this.item,
    this.note,
    this.onlyDue = false,
    this.canPick = false,
  });
  final GoRouterState state;
  final Vehicle vehicle;

  /// What is being changed. Null for a new one.
  final CareItem? item;

  /// Where a new one starts from.
  final LocalRecord? note;
  final bool onlyDue, canPick;

  @override
  ConsumerState<_ReminderForm> createState() => _ReminderFormState();
}

class _ReminderFormState extends ConsumerState<_ReminderForm> {
  static const _longestTitle = 200, _longestNotes = 5000;

  /// Kept for another try, so a lost answer never leaves two.
  final _clientId = const Uuid().v4();
  final _title = TextEditingController(), _odometer = TextEditingController(), _notes = TextEditingController();
  late final Formats _formats;
  late Vehicle _vehicle = widget.vehicle;
  String? _date;
  bool _picking = false, _busy = false;
  String? _titleProblem, _odometerProblem, _notesProblem, _problem;

  @override
  void initState() {
    super.initState();
    // A confirmation from the last save would cover this one's save button.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.of(context).removeCurrentSnackBar();
    });
    final mine = ref.read(formatsProvider), before = widget.item?.reminder, due = before?.dueOdometer;
    // The number stays in the unit it was entered in, so saving it again changes nothing.
    _formats = Formats(
      mine.language,
      Units(
        distance: due == null ? mine.units.distance : DistanceUnit.values.byName(due.enteredUnit.value),
        volume: mine.units.volume,
      ),
    );
    _date = before?.dueDate;
    if (due != null) _odometer.text = _formats.write(Decimal.parse(due.enteredValue));
    if (before != null) {
      _title.text = before.title;
      _notes.text = before.notes;
    } else if (widget.note case final note?) {
      final first = note.notes.trim().split('\n').first.trim();
      _title.text = String.fromCharCodes(first.runes.take(_longestTitle));
      if (note.notes.trim() != _title.text) _notes.text = note.notes.trim();
    }
  }

  @override
  void dispose() {
    for (final field in [_title, _odometer, _notes]) {
      field.dispose();
    }
    super.dispose();
  }

  void _close() {
    final item = widget.item;
    closeForm(context, widget.state, item == null ? beneathSheet(widget.state) : Routes.reminder(item.reminder.id));
  }

  Future<void> _pickDate() async {
    final now = ref.read(clockProvider)();
    final day = await showDatePicker(
      context: context,
      initialDate: _date == null ? now : DateTime.parse(_date!),
      firstDate: DateTime(1885),
      lastDate: DateTime(now.year + 100),
    );
    if (day != null && mounted) setState(() => _date = isoDay(day));
  }

  Future<void> _save() async {
    final account = ref.read(accountIdProvider);
    if (_busy || account == null) return;
    final s = Strings.of(context);
    final title = _title.text.trim(), notes = _notes.text.trim(), typed = _odometer.text.trim();
    final value = typed.isEmpty ? null : _formats.read(typed);
    setState(() {
      _problem = null;
      _titleProblem = title.isEmpty
          ? s.careTitleMissing
          : title.runes.length > _longestTitle
          ? s.careTitleLong
          : null;
      _notesProblem = notes.runes.length > _longestNotes ? s.expenseNoteInvalid : null;
      _odometerProblem = typed.isEmpty
          ? null
          : value == null || value.scale > 1
          ? s.numberInvalid(_formats.write(Decimal.parse('18742.5')))
          : value > Formats.largestReading
          ? s.readingTooLarge(_formats.write(Formats.largestReading))
          : null;
    });
    if ((_titleProblem ?? _notesProblem ?? _odometerProblem) != null) return;
    final due = value == null
        ? null
        : DueOdometerRequest(enteredValue: '$value', enteredUnit: ReadingUnit.fromJson(_formats.units.distance.name));
    final reminders = ref.read(remindersProvider(account).notifier);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (widget.item case final item?) {
        await reminders.edit(
          item.reminder,
          ReminderDetailsRequest(title: title, notes: notes, dueDate: _date, dueOdometer: due),
        );
      } else {
        await reminders.create(
          _vehicle.garageId,
          NewReminderRequest(
            clientId: _clientId,
            vehicleId: _vehicle.id,
            title: title,
            notes: notes,
            dueDate: _date,
            dueOdometer: due,
          ),
        );
        rememberVehicle(account, _vehicle.id);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = careProblem(error, s);
        });
      }
      return;
    }
    if (messenger.mounted) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(s.careSaved)));
    }
    if (mounted) _close();
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context), signal = Signal.of(context), item = widget.item;
    const gap = SizedBox(height: Space.lg);
    return FormFrame(
      title: item == null
          ? s.careReminder
          : !widget.onlyDue
          ? s.careEdit
          : item.group == CareGroup.planned
          ? s.careSchedule
          : s.careReschedule,
      onClose: _close,
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_problem case final problem?) ...[
            Notice(problem, tone: NoticeTone.problem),
            const SizedBox(height: Space.sm),
          ],
          ActionButton(
            label: _busy
                ? s.saving
                : item == null
                ? s.careSave
                : s.saveChanges,
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
      children: [
        TargetVehicle(
          _vehicle,
          open: widget.canPick ? _picking : null,
          onPressed: () => setState(() => _picking = !_picking && !_busy),
        ),
        if (_picking)
          for (final other in ref.watch(vehiclesProvider))
            VehicleRow(
              other,
              selected: other.id == _vehicle.id,
              trailing: other.id == _vehicle.id ? SignalIcons.check : null,
              onPressed: () => setState(() {
                _vehicle = other;
                _picking = false;
              }),
            ),
        gap,
        if (widget.onlyDue)
          Text(
            item!.reminder.title,
            style: sans(17, weight: FontWeight.w600, color: signal.ink),
          )
        else
          LabelledField(
            label: s.careTitle,
            controller: _title,
            capitalization: TextCapitalization.sentences,
            problem: _titleProblem,
          ),
        gap,
        DateField(
          label: s.careDueDate,
          value: _date == null ? null : _formats.date(_date!),
          onPressed: _pickDate,
          onClear: () => setState(() => _date = null),
        ),
        gap,
        LabelledField(
          label: s.careDueOdometer(_formats.distanceUnit),
          controller: _odometer,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: widget.onlyDue ? TextInputAction.done : TextInputAction.next,
          onSubmitted: widget.onlyDue ? _save : null,
          problem: _odometerProblem,
        ),
        const SizedBox(height: 10),
        Text(s.careDueHint, style: sans(14, color: signal.muted)),
        if (!widget.onlyDue) ...[
          gap,
          LabelledField(
            label: s.noteOptional,
            controller: _notes,
            lines: 3,
            capitalization: TextCapitalization.sentences,
            problem: _notesProblem,
          ),
        ],
      ],
    );
  }
}
