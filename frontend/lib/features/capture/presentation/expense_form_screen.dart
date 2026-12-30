import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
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
import '../../history/domain/timeline.dart';
import '../../history/domain/vehicle_distance.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import '../domain/expense.dart';
import 'capture_draft.dart';
import 'category_field.dart';
import 'saved_notice.dart';
import 'target_vehicle.dart';

/// Keep the currency and input format in which the owner started this payment.
class _Draft {
  _Draft(this.at, this.currency, this.formats, {required this.id});
  DateTime at;
  final String currency;
  final Formats formats;
  final String id;
  final amount = TextEditingController(), label = TextEditingController();
  final reading = TextEditingController(), note = TextEditingController();
  ExpenseCategory category = ExpenseCategory.parking;
  final files = <NewFile>[];
  bool busy = false;
}

class ExpenseFormScreen extends ConsumerWidget {
  const ExpenseFormScreen({super.key, this.edit, required this.state});
  final RecordEdit? edit;
  final GoRouterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountIdProvider);
    if (account == null) return ColoredBox(color: Signal.of(context).surface);
    final garage = ref.watch(personalGarageProvider(account)).value;
    final active = ref.watch(vehiclesProvider);
    final strings = Strings.of(context);
    if (garage == null || active.isEmpty) {
      return FormFrame(
        title: strings.expense,
        onClose: () => closeForm(context, state, beneathSheet(state)),
        children: [
          if (!ref.watch(vehicleListProvider).hasValue)
            const VehiclesNotReady()
          else ...[
            Text(strings.addNeedsVehicle),
            const SizedBox(height: Space.lg),
            ActionButton(
              label: strings.addVehicle,
              onPressed: () => Router.neglect(context, () => context.go(Routes.newVehicle)),
            ),
          ],
        ],
      );
    }
    Widget form(CaptureDraft? draft) => _ExpenseForm(
      edit: edit,
      capture: draft,
      key: ValueKey(account),
      state: state,
      account: account,
      garage: garage,
    );
    if (edit != null) return form(null);
    return CaptureHost(
      key: ValueKey((account, garage.id)),
      account: account,
      active: active,
      type: RecordType.expense,
      currency: garage.currency,
      target: state.uri.queryParameters['vehicle'],
      resumed: state.uri.queryParameters.containsKey('resumed'),
      builder: form,
    );
  }
}

class _ExpenseForm extends ConsumerStatefulWidget {
  const _ExpenseForm({
    super.key,
    required this.capture,
    required this.edit,
    required this.state,
    required this.account,
    required this.garage,
  });
  final RecordEdit? edit;
  final GoRouterState state;
  final CaptureDraft? capture;
  final String account;
  final Garage garage;
  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  late final _shown = ref.read(unsavedFilesProvider);
  late Vehicle _vehicle;
  late _Draft _draft;
  String? _previousCurrency;
  bool _picking = false;
  String? _problem;
  Contradiction? _warning;
  Timer? _settling;

  /// The reminders this payment completes.
  late final _completion = CompletionDraft(capture: widget.capture, edit: widget.edit);

  DateTime _now() => ref.read(clockProvider)();
  void _close() => closeForm(context, widget.state, beneathSheet(widget.state));

  @override
  void initState() {
    super.initState();
    // A confirmation from the last save would cover the next payment's save button.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.of(context).removeCurrentSnackBar();
    });

    if (widget.edit case final edit?) {
      final row = edit.initial, formats = edit.formats(ref.read(formatsProvider));
      final active = ref.read(vehiclesProvider);
      final all = ref.read(vehicleListProvider).value ?? active;
      _vehicle =
          active.where((v) => v.id == row.vehicleId).firstOrNull ??
          all.where((v) => v.id == row.vehicleId).firstOrNull ??
          active.first;
      var currency = row.currency;
      if (edit.original.syncStatus == SyncStatus.failed && currency.isNotEmpty && currency != widget.garage.currency) {
        _previousCurrency = currency;
        currency = widget.garage.currency;
      }
      _draft = _Draft(row.occurredAt.toLocal(), currency, formats, id: row.clientId)
        ..category = row.expense!.category
        ..amount.text = editNumber(formats, row.totalAmount)
        ..label.text = row.expense!.label
        ..reading.text = editNumber(formats, row.enteredValue)
        ..note.text = row.notes;
      return;
    }
    final capture = widget.capture!;
    _vehicle = capture.vehicle;
    _draft = _Draft(capture.at, capture.currency, capture.formats, id: capture.clientId)..files.addAll(capture.files);
    if (capture.values['category'] case final String category) {
      _draft.category = ExpenseCategory.values.asNameMap()[category] ?? _draft.category;
    }
    capture.bind({'amount': _draft.amount, 'label': _draft.label, 'reading': _draft.reading, 'notes': _draft.note});
    for (final file in _draft.files) {
      _shown[file.clientId] = file;
    }
  }

  @override
  void dispose() {
    _settling?.cancel();
    for (final file in _draft.files) {
      _shown.remove(file.clientId);
    }
    for (final field in [_draft.amount, _draft.label, _draft.reading, _draft.note]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _pickTime() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _draft.at,
      firstDate: DateTime(1885),
      lastDate: _now(),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_draft.at));
    if (time == null || !mounted) return;
    setState(() {
      _draft.at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      widget.capture?.put('at', _draft.at.toUtc().toIso8601String());
      _warning = null;
      _problem = null;
      _completion.asked = null;
    });
  }

  /// What the form says about this payment, for the reminders it can complete.
  CompletingEntry _completing() {
    final formats = _draft.formats, value = formats.read(_draft.reading.text), unit = formats.units.distance;
    final sound = value != null && value.scale <= 1 && value <= Formats.largestReading;
    return CompletingEntry(
      vehicleId: _vehicle.id,
      at: _draft.at,
      payment: Expense(category: _draft.category, label: _draft.label.text.trim()),
      mark: sound ? Mark(value, unit, _draft.at.toUtc()) : null,
      reading: sound ? Observation(id: _draft.id, at: _draft.at.toUtc(), value: value, unit: unit) : null,
    );
  }

  Future<void> _save() async {
    final draft = _draft;
    if (widget.capture?.saving == true || draft.busy || (_settling?.isActive ?? false)) return;
    final strings = Strings.of(context);
    final formats = draft.formats;
    final amount = formats.read(draft.amount.text);
    final value = formats.read(draft.reading.text);
    final label = draft.label.text.trim(), notes = draft.note.text.trim();
    void fail(String problem) => setState(() => _problem = problem);
    if (amount == null || amount.scale > 3 || amount >= Decimal.parse('100000000000000')) {
      return fail(strings.expenseAmountInvalid);
    }
    if (label.runes.length > 80) return fail(strings.expenseLabelInvalid);
    if (notes.runes.length > 5000) return fail(strings.expenseNoteInvalid);
    if (draft.at.isAfter(_now())) return fail(strings.inFuture);
    if (draft.reading.text.trim().isNotEmpty) {
      if (value == null || value.scale > 1) return fail(strings.numberInvalid(formats.write(Decimal.parse('18742.5'))));
      if (value > Formats.largestReading) return fail(strings.readingTooLarge(formats.write(Formats.largestReading)));
      final found = distanceForEdit(
        ref,
        _vehicle.id,
        widget.edit,
      ).contradiction(Observation(id: draft.id, at: draft.at, value: value, unit: formats.units.distance));
      if (found != null && (found.neighbour.id != _warning?.neighbour.id || found.below != _warning?.below)) {
        _settling = Timer(kDoubleTapTimeout, () {});
        return setState(() {
          _problem = null;
          _warning = found;
        });
      }
    }
    final completing = _completing(), completes = _completion.read(ref, completing);
    final question = _completion.question(completing, completes, _now(), strings, formats);
    if (question != null && question != _completion.asked) {
      _settling = Timer(kDoubleTapTimeout, () {});
      return setState(() {
        _problem = null;
        _completion.asked = question;
      });
    }
    _completion.asked = question;
    final entry = NewExpense(
      completes: CompletionDraft.result(completing, completes),
      clientId: draft.id,
      garageId: widget.garage.id,
      vehicleId: _vehicle.id,
      occurredAt: draft.at,
      totalAmount: amount,
      currency: draft.currency,
      expense: Expense(category: draft.category, label: label),
      value: value,
      unit: value == null ? null : formats.units.distance,
      km: value == null ? null : formats.readingToKm(value),
      notes: notes,
    );
    final account = widget.account;
    final sync = ref.read(syncProvider(account).notifier);
    final messenger = ScaffoldMessenger.of(context);
    final created = widget.edit == null;
    final fileIds = {for (final file in draft.files) file.clientId};
    final store = ref.read(attachmentStoreProvider(account));
    setState(() {
      draft.busy = true;
      widget.capture?.saving = true;
      _problem = null;
    });
    final String id;
    final capture = widget.capture;
    try {
      id =
          await (widget.edit?.save(ref, entry) ??
              store.addRecord(entry, List.of(draft.files), draftId: widget.capture?.completedId));
    } on Object catch (error) {
      draft.busy = false;
      capture?.saving = false;
      if (mounted) {
        fail(
          widget.edit != null
              ? changeProblem(error, strings)
              : error is StorageUnavailable
              ? strings.storageUnavailable
              : error is OtherAppVersion
              ? strings.notSavedVersion
              : strings.expenseFailed,
        );
      }
      return;
    }

    rememberVehicle(account, entry.vehicleId);
    if (messenger.mounted) {
      confirmSaved(messenger, account, id, created ? entry : null, fileIds);
    }
    if (created) unawaited(sync.sync(pull: false));
    if (mounted) _close();
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context), signal = Signal.of(context);
    final draft = _draft, formats = draft.formats;
    final active = ref.watch(vehiclesProvider);
    final available = active.any((v) => v.id == _vehicle.id);
    final timeline = ref.watch(timelineProvider);
    final choices = frequentExpenses(timeline.value ?? const [], _vehicle.id);
    ref.watch(syncProvider(widget.account).select((_) => null));
    final warning = _warning;
    final problem =
        _problem ??
        (timeline.error is StorageUnavailable
            ? s.storageUnavailable
            : widget.capture?.failed == true
            ? s.draftFailed
            : null);
    const gap = SizedBox(height: Space.lg);
    const number = TextInputType.numberWithOptions(decimal: true);
    return FormFrame(
      title: widget.edit != null ? s.editRecord : s.expense,
      onClose: _close,
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (problem != null)
            Notice(problem, tone: NoticeTone.problem)
          else if (warning != null)
            Notice(
              warning.below
                  ? s.changeBelow(formats.travelled(warning.neighbour.km), formats.moment(warning.neighbour.at))
                  : s.readingAbove(formats.travelled(warning.neighbour.km), formats.moment(warning.neighbour.at)),
              tone: NoticeTone.warning,
            ),
          if (problem == null)
            if (_completion.asked case final question?) ...[
              if (warning != null) const SizedBox(height: Space.sm),
              Notice(question, tone: NoticeTone.warning),
            ],
          if (warning != null || problem != null || _completion.asked != null) const SizedBox(height: Space.sm),
          ActionButton(
            label: draft.busy
                ? s.saving
                : _completion.asked != null
                ? s.careConfirmSave
                : warning == null
                ? widget.edit != null
                      ? s.saveChanges
                      : s.saveExpense
                : s.saveAnyway,
            onPressed: draft.busy || !available ? null : _save,
          ),
        ],
      ),
      children: [
        if (widget.capture case final CaptureDraft capture when capture.restored) ResumeNotice(capture),
        if (widget.edit?.draft != null) Notice(s.reviewNotice, tone: NoticeTone.warning),
        if (_previousCurrency case final previous?) ...[
          Notice(s.currencyUpdatedNotice(previous, draft.currency), tone: NoticeTone.warning),
          const SizedBox(height: Space.sm),
        ],
        if (available)
          TargetVehicle(
            _vehicle,
            open: (widget.edit == null || widget.edit!.original.syncStatus == SyncStatus.failed) && active.length > 1
                ? _picking
                : null,
            onPressed: () {
              if (!draft.busy) setState(() => _picking = !_picking);
            },
          )
        else
          FieldProblem(s.vehicleMissing),
        if ((widget.edit == null || widget.edit!.original.syncStatus == SyncStatus.failed) && (_picking || !available))
          for (final other in active)
            VehicleRow(
              other,
              selected: other.id == _vehicle.id,
              trailing: other.id == _vehicle.id ? SignalIcons.check : null,
              onPressed: () => setState(() {
                if (draft.busy) return;
                _picking = false;
                if (widget.capture != null) {
                  widget.capture!.changeVehicle(other);
                } else {
                  _vehicle = other;
                }
              }),
            ),
        gap,
        LabelledField(
          label: '${s.expenseAmount} (${draft.currency})',
          controller: draft.amount,
          keyboard: number,
          onSubmitted: _save,
          textInputAction: TextInputAction.done,
        ),
        if (choices.isNotEmpty) ...[
          gap,
          Text(s.expenseFrequent, style: sans(15, color: signal.ink)),
          Wrap(
            spacing: Space.sm,
            children: [
              for (final choice in choices)
                TextButton(
                  onPressed: () => setState(() {
                    draft.category = choice.category;
                    widget.capture?.put('category', draft.category.name);
                    draft.label.text = choice.label;
                  }),
                  child: Text(choice.title(s), style: sans(15, color: signal.action)),
                ),
            ],
          ),
        ],
        gap,
        CategoryField(
          draft.category,
          onChanged: (category) => setState(() {
            draft.category = category;
            _completion.asked = null;
            widget.capture?.put('category', category.name);
          }),
        ),
        gap,
        LabelledField(label: s.expenseLabel, controller: draft.label),
        gap,
        DateField(label: s.dateAndTime, value: formats.moment(draft.at), onPressed: _pickTime),
        gap,
        if (available)
          CompletionFields(
            _completion,
            entry: _completing,
            typing: [draft.label, draft.reading],
            enabled: !draft.busy,
            onChanged: () => setState(() {}),
          ),
        LabelledField(
          label: '${s.expenseReading} · ${formats.distanceUnit}',
          controller: draft.reading,
          keyboard: number,
          onChanged: () => setState(() {
            _warning = null;
            _completion.asked = null;
          }),
        ),
        gap,
        LabelledField(
          label: s.noteOptional,
          controller: draft.note,
          lines: 3,
          capitalization: TextCapitalization.sentences,
        ),
        gap,
        if (widget.edit == null) ...[
          Text(
            s.filesOptional,
            style: sans(15, weight: FontWeight.w500, color: signal.ink),
          ),
          const SizedBox(height: Space.xs),
          Text(s.filesHint(ref.watch(installationProvider).attachmentMaxMb), style: sans(14, color: signal.muted)),
          const SizedBox(height: 10),
          FileRows(
            rows: [
              for (final file in draft.files)
                FileRow(
                  key: ValueKey(file.clientId),
                  name: file.name,
                  kind: file.kind,
                  size: file.bytes.length,
                  photo: file.kind == AttachmentKind.image ? file.bytes : null,
                  onOpen: () => openFile(context, file.clientId, widget.state.uri.path),
                  onRemove: draft.busy
                      ? null
                      : () => setState(() {
                          draft.files.remove(file);
                          widget.capture?.attach(draft.files);
                          _shown.remove(file.clientId);
                        }),
                ),
            ],
          ),
          AddFiles(
            onPicked: draft.busy
                ? null
                : (files) => setState(() {
                    draft.files.addAll(files);
                    widget.capture?.attach(draft.files);
                    for (final file in files) {
                      _shown[file.clientId] = file;
                    }
                  }),
          ),
        ],
      ],
    );
  }
}
