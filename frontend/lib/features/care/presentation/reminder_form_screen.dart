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
import '../../../core/storage/local_store.dart';
import '../../capture/domain/expense.dart';
import '../../capture/domain/maintenance.dart';
import '../../capture/presentation/category_field.dart';
import '../../capture/presentation/maintenance_fields.dart';
import '../../capture/presentation/target_vehicle.dart';
import '../../garage/data/garage_repository.dart';
import '../../history/domain/corrections.dart' show editNumber;
import '../../history/domain/timeline.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import '../domain/reminders.dart';
import 'repeat_fields.dart';

/// Adds a reminder or a schedule, from a note, a visit or a payment if the
/// address names one, or changes the one the address names.
class ReminderFormScreen extends ConsumerStatefulWidget {
  const ReminderFormScreen({super.key, required this.state});
  final GoRouterState state;

  @override
  ConsumerState<ReminderFormScreen> createState() => _ReminderFormScreenState();
}

class _ReminderFormScreenState extends ConsumerState<ReminderFormScreen> {
  GoRouterState get state => widget.state;
  String? _seenVisit;

  @override
  void initState() {
    super.initState();
    // Opened by its address, the form is alone. No page underneath has fetched the visits that say
    // when the work was last done.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || openedFrom(state) != null) return;
      if (ref.read(accountIdProvider) case final account?) unawaited(ref.read(syncProvider(account).notifier).sync());
    });
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountIdProvider);
    if (account == null) return ColoredBox(color: Signal.of(context).surface);
    // The page underneath is asleep, and with it everything only it uses.
    ref.watch(syncProvider(account).select((_) => null));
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
    final noteId = query['note'], visitId = query['visit'], logged = query['logged'] != null;
    final visit = timeline.value
        ?.where((record) => record.clientId == visitId && (record.maintenanceJson ?? record.expenseJson) != null)
        .firstOrNull;
    if (visit != null) _seenVisit = visitId;
    // A visit saved a moment ago can take another one to arrive here, and an older one a sync.
    final awaited =
        visitId != null &&
        visit == null &&
        _seenVisit != visitId &&
        (logged || !ref.watch(historyCompleteProvider(null)));
    if ((noteId ?? visitId) != null && timeline.isLoading || awaited) {
      return _frame(context, s.careReminder, [
        Text(s.openingRecords, style: sans(15, color: Signal.of(context).muted)),
      ]);
    }
    if (visitId != null && visit == null) {
      return _frame(context, s.careReminder, [Notice(s.recordGone, tone: NoticeTone.information)]);
    }
    final note = timeline.value?.where((record) => record.clientId == noteId && record.noteJson != null).firstOrNull;
    final chosen = ref.watch(chosenVehicleProvider);
    final fixed = active.where((vehicle) => vehicle.id == (note ?? visit)?.vehicleId).firstOrNull ?? chosen;
    return _ReminderForm(
      state: state,
      note: note,
      visit: visit,
      logged: logged,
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
    this.visit,
    this.logged = false,
    this.onlyDue = false,
    this.canPick = false,
  });
  final GoRouterState state;
  final Vehicle vehicle;

  /// What is being changed. Null for a new one.
  final CareItem? item;

  /// Where a new one starts from.
  final LocalRecord? note, visit;

  /// Whether [visit] was saved a moment ago, on the way here.
  final bool logged;
  final bool onlyDue, canPick;

  @override
  ConsumerState<_ReminderForm> createState() => _ReminderFormState();
}

class _ReminderFormState extends ConsumerState<_ReminderForm> {
  static const _longestTitle = 200, _longestNotes = 5000;

  /// Kept for another try, so a lost answer never leaves two.
  final _clientId = const Uuid().v4();
  final _title = TextEditingController(), _notes = TextEditingController();
  late final Formats _formats = ref.read(formatsProvider);
  late final _odometer = DistanceInput(_formats);
  late final _repeat = RepeatDraft(_formats, before: widget.item?.reminder, visit: widget.visit);
  late Vehicle _vehicle = widget.vehicle;
  String? _date;
  bool _picking = false, _busy = false;
  String? _titleProblem, _notesProblem, _paymentProblem, _problem;

  /// Whether it is something to pay, and what the expense form will start with.
  bool _pays = false;
  ExpenseCategory _category = ExpenseCategory.insurance;
  final _label = TextEditingController(), _amount = TextEditingController();

  /// The garage's. An amount in another one is not offered again, as with Repeat.
  late final _currency = ref.read(personalGarageProvider(ref.read(accountIdProvider)!)).value?.currency ?? '';

  /// The title that came from the category. Typing another one keeps it.
  String? _named;

  @override
  void initState() {
    super.initState();
    // Keep Undo for a visit that led directly to this form.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.logged) ScaffoldMessenger.of(context).removeCurrentSnackBar();
    });
    final before = widget.item?.reminder;
    _date = before?.dueDate;
    if (before?.dueOdometer case final due?) {
      _odometer.fill(due.enteredValue, DistanceUnit.values.byName(due.enteredUnit.value));
    }
    if (before?.payment case final payment?) {
      _pay(payment.category, payment.label, payment.currency == _currency ? payment.totalAmount : null);
    } else if (widget.visit?.expense case final paid?) {
      _pay(paid.category, paid.label, widget.visit!.currency == _currency ? widget.visit!.totalAmount : null);
    }
    if (before != null) {
      _title.text = before.title;
      _notes.text = before.notes;
    } else if (widget.note case final note?) {
      final first = note.notes.trim().split('\n').first.trim();
      _title.text = String.fromCharCodes(first.runes.take(_longestTitle));
      if (note.notes.trim() != _title.text) _notes.text = note.notes.trim();
    } else if (widget.visit case final visit?) {
      _title.text = visit.description;
    }
    ref.listenManual(timelineProvider, (_, _) {
      if (mounted) setState(_suggest);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Its words are in the owner's language, which initState cannot read.
    _nameIt();
    _suggest();
  }

  void _pay(ExpenseCategory category, String label, String? amount) {
    _pays = true;
    _category = category;
    _label.text = label;
    _amount.text = editNumber(_formats, amount);
  }

  void _nameIt() {
    if (_pays && (_title.text.isEmpty || _title.text == _named)) {
      _title.text = _named = Expense(category: _category, label: _label.text.trim()).title(Strings.of(context));
    }
  }

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    _title.dispose();
    _notes.dispose();
    _odometer.dispose();
    _repeat.dispose();
    super.dispose();
  }

  void _close() {
    final item = widget.item;
    closeForm(context, widget.state, item == null ? beneathSheet(widget.state) : Routes.reminder(item.reminder.id));
  }

  void _suggest() {
    _repeat
      ..pays = _pays
      ..renews = _pays && {ExpenseCategory.insurance, ExpenseCategory.registrationTax}.contains(_category);
    final records = ref.read(timelineProvider).value ?? const <LocalRecord>[];
    _repeat.suggest(
      () => _pays
          ? lastPaymentFor(_category, _label.text, _vehicle.id, records)
          : lastVisitFor(_title.text, _vehicle.id, records),
    );
  }

  Future<void> _pickLast() async {
    final now = ref.read(clockProvider)();
    final day = await showDatePicker(
      context: context,
      initialDate: _repeat.lastDay == null ? now : DateTime.parse(_repeat.lastDay!),
      firstDate: DateTime(1885),
      lastDate: now,
    );
    if (day != null && mounted) setState(() => _repeat.chooseLast(day));
  }

  /// The next date and distance that count: both for work done once, and for a schedule only what it
  /// repeats by.
  bool get _byDate => !_repeat.on || !_repeat.fromLast && _repeat.byTime;
  bool get _byDistance => !_repeat.on || !_repeat.fromLast && _repeat.byDistance;

  Future<void> _pickDate() async {
    final now = ref.read(clockProvider)();
    final day = await showDatePicker(
      context: context,
      initialDate: _date == null ? now : DateTime.parse(_date!),
      firstDate: DateTime(1885),
      lastDate: DateTime(now.year + 100),
    );
    if (day == null || !mounted) return;
    setState(() {
      _date = isoDay(day);
      _repeat.nextProblem = null;
    });
  }

  Future<void> _save() async {
    final account = ref.read(accountIdProvider);
    if (_busy || account == null) return;
    final s = Strings.of(context);
    final title = _title.text.trim(), notes = _notes.text.trim();
    // One that still waits for its reading can go on waiting.
    final waits = _repeat.byDistance && (widget.item?.awaitsReading ?? false);
    final hasNext = waits || _byDate && _date != null || _byDistance && !_odometer.isEmpty;
    final amount = _formats.read(_amount.text), label = _label.text.trim();
    var sound = true;
    setState(() {
      _problem = null;
      _titleProblem = title.isEmpty
          ? s.careTitleMissing
          : title.runes.length > _longestTitle
          ? s.careTitleLong
          : null;
      _paymentProblem = !_pays
          ? null
          : label.runes.length > 80
          ? s.expenseLabelInvalid
          : _amount.text.trim().isNotEmpty &&
                (amount == null || amount.scale > 3 || amount >= Decimal.parse('100000000000000'))
          ? s.expenseAmountInvalid
          : null;
      _notesProblem = notes.runes.length > _longestNotes ? s.expenseNoteInvalid : null;
      sound = _repeat.check(s, hasNext: hasNext);
      if (_byDistance && !_odometer.check(s)) sound = false;
    });
    if (!sound || (_titleProblem ?? _notesProblem ?? _paymentProblem) != null) return;
    final due = _byDistance ? _odometer.request : null, date = _byDate ? _date : null;
    final details = ReminderDetailsRequest(
      title: title,
      notes: notes,
      dueDate: date,
      dueOdometer: due == null
          ? null
          : DueOdometerRequest(enteredValue: due.enteredValue, enteredUnit: due.enteredUnit),
      repeat: _repeat.request,
      lastDone: _repeat.lastDone(ref.read(clockProvider)()),
      warnDays: _repeat.warnDaysValue,
      warnDistance: _repeat.warnDistance.request,
      payment: _pays
          ? PaymentRequest(
              category: _category,
              label: label,
              totalAmount: amount?.toString(),
              currency: amount == null ? '' : _currency,
            )
          : null,
    );
    final reminders = ref.read(remindersProvider(account).notifier);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (widget.item case final item?) {
        await reminders.edit(item.reminder, details);
      } else {
        await reminders.create(
          _vehicle.garageId,
          NewReminderRequest(
            clientId: _clientId,
            vehicleId: _vehicle.id,
            title: title,
            notes: notes,
            dueDate: details.dueDate,
            dueOdometer: details.dueOdometer,
            repeat: details.repeat,
            lastDone: details.lastDone,
            warnDays: details.warnDays,
            warnDistance: details.warnDistance,
            payment: details.payment,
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

  /// What the expense form will start with.
  List<Widget> _payment(Strings s, Signal signal) {
    const gap = SizedBox(height: Space.lg);
    void changed() => setState(() {
      _paymentProblem = null;
      _nameIt();
      _suggest();
    });
    return [
      CategoryField(
        _category,
        onChanged: (category) {
          _category = category;
          changed();
        },
      ),
      gap,
      LabelledField(label: s.expenseLabel, controller: _label, onChanged: changed),
      gap,
      LabelledField(
        label: s.careUsualAmount(_currency),
        controller: _amount,
        keyboard: const TextInputType.numberWithOptions(decimal: true),
        problem: _paymentProblem,
        onChanged: changed,
      ),
      const SizedBox(height: 10),
      Text(s.careUsualHint, style: sans(14, color: signal.muted)),
      gap,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context), signal = Signal.of(context), item = widget.item;
    const gap = SizedBox(height: Space.lg);
    final repeats = _repeat.on;
    final date = DateField(
      label: repeats ? s.careNextDate : s.careDueDate,
      value: _date == null ? null : _formats.date(_date!),
      onPressed: _pickDate,
      onClear: () => setState(() => _date = null),
    );
    final odometer = LabelledField(
      label: repeats ? s.careNextOdometer(_odometer.unit) : s.careDueOdometer(_odometer.unit),
      controller: _odometer.text,
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: widget.onlyDue ? TextInputAction.done : TextInputAction.next,
      onChanged: () => setState(() => _odometer.problem = _repeat.nextProblem = null),
      onSubmitted: widget.onlyDue ? _save : null,
      problem: _odometer.problem,
    );
    // From a visit with several tasks, its owner says which one repeats.
    final tasks = item != null || widget.note != null || _pays
        ? const <String>[]
        : widget.visit == null
        ? visitSuggestions(_vehicle, ref.watch(timelineProvider).value ?? const [], s).toList()
        : visitTasks(widget.visit!).toList();
    return FormFrame(
      title: item == null
          ? s.careReminder
          : !widget.onlyDue
          ? s.careEdit
          : item.group == CareGroup.planned
          ? s.careSchedule
          : s.careReschedule,
      onClose: _close,
      keepNoticeVisible: widget.logged,
      action: Column(
        mainAxisSize: MainAxisSize.min,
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
        if (widget.logged) ...[
          Notice(s.careVisitLogged, tone: NoticeTone.information),
          const SizedBox(height: Space.md),
        ],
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
                _repeat.changeVehicle();
                _suggest();
              }),
            ),
        gap,
        if (widget.onlyDue)
          Text(
            item!.reminder.title,
            style: sans(17, weight: FontWeight.w600, color: signal.ink),
          )
        else ...[
          if (widget.visit == null) ...[
            SegmentedChoice(
              label: s.careKind,
              options: {false: s.careWork, true: s.carePayment},
              selected: _pays,
              onSelected: (pays) => setState(() {
                if (!pays && _title.text == _named) _title.text = '';
                _pays = pays;
                _nameIt();
                _suggest();
              }),
            ),
            gap,
          ],
          if (_pays) ..._payment(s, signal),
          LabelledField(
            label: s.careTitle,
            controller: _title,
            capitalization: TextCapitalization.sentences,
            problem: _titleProblem,
            onChanged: () => setState(() {
              _titleProblem = null;
              _suggest();
            }),
          ),
          if (tasks.length > 1)
            TaskChoices(
              tasks,
              onChosen: (task) => setState(() {
                _title.text = task;
                _titleProblem = null;
                _suggest();
              }),
            ),
          if (tasks.length > 1) const SizedBox(height: Space.sm) else gap,
          ..._repeat.rhythm(context, setState),
        ],
        gap,
        if (repeats)
          ..._repeat.next(
            context,
            setState,
            known: [if (_repeat.byTime) date, if (_repeat.byDistance) odometer],
            pickLast: _pickLast,
            now: ref.watch(clockProvider)(),
          )
        else ...[
          date,
          if (!_pays || !_odometer.isEmpty) ...[gap, odometer],
          const SizedBox(height: 10),
          Text(_pays ? s.careDueDateHint : s.careDueHint, style: sans(14, color: signal.muted)),
        ],
        if (!widget.onlyDue) ...[
          gap,
          LabelledField(
            label: s.noteOptional,
            controller: _notes,
            lines: 3,
            capitalization: TextCapitalization.sentences,
            problem: _notesProblem,
          ),
          const SizedBox(height: Space.xl),
          ..._repeat.more(context, setState),
        ],
      ],
    );
  }
}
