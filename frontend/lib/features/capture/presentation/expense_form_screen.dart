import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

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
import '../../../core/storage/local_store.dart';
import '../../attachments/domain/attachments.dart';
import '../../attachments/presentation/add_files.dart';
import '../../attachments/presentation/file_row.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../garage/data/garage_repository.dart';
import '../../history/domain/timeline.dart';
import '../../history/domain/vehicle_distance.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import '../../history/domain/corrections.dart';
import '../domain/expense.dart';
import 'saved_notice.dart';
import 'target_vehicle.dart';

/// Back keeps unfinished entries in memory. A changed garage currency cannot reinterpret one.
class _Draft {
  _Draft(this.at, this.currency, this.formats, {String? clientId}) : id = clientId ?? const Uuid().v4();
  DateTime at;
  final String currency;
  final Formats formats;
  final String id;
  final amount = TextEditingController(), label = TextEditingController();
  final reading = TextEditingController(), note = TextEditingController();
  ExpenseCategory category = ExpenseCategory.parking;
  final files = <NewFile>[];
  bool busy = false;
  bool get empty =>
      amount.text.isEmpty &&
      label.text.isEmpty &&
      reading.text.isEmpty &&
      note.text.isEmpty &&
      files.isEmpty &&
      category == ExpenseCategory.parking &&
      !changedTime;
  bool changedTime = false;
}

final _drafts = Provider((ref) {
  final drafts = <(String, String), _Draft>{};
  ref.listen(authControllerProvider, (_, auth) {
    if (auth is SignedOut && !auth.sessionEnded) drafts.clear();
  });
  return drafts;
});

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
    return _ExpenseForm(edit: edit, key: ValueKey(account), state: state, account: account, garage: garage);
  }
}

class _ExpenseForm extends ConsumerStatefulWidget {
  const _ExpenseForm({super.key, required this.edit, required this.state, required this.account, required this.garage});
  final RecordEdit? edit;
  final GoRouterState state;
  final String account;
  final Garage garage;
  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  late final _pending = ref.read(_drafts);
  late final String _account;
  late final _shown = ref.read(unsavedFilesProvider);
  late Vehicle _vehicle;
  late _Draft _draft;
  bool _picking = false;
  String? _problem;
  Contradiction? _warning;
  Timer? _settling;

  DateTime _now() => ref.read(clockProvider)();
  void _close() => closeForm(context, widget.state, beneathSheet(widget.state));

  @override
  void initState() {
    super.initState();
    // A confirmation from the last save would cover the next payment's save button.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.of(context).removeCurrentSnackBar();
    });
    _account = widget.account;
    if (widget.edit case final edit?) {
      final row = edit.initial, formats = edit.formats(ref.read(formatsProvider));
      _vehicle = ref.read(vehiclesProvider).firstWhere((v) => v.id == row.vehicleId);
      _draft = _Draft(row.occurredAt.toLocal(), row.currency, formats, clientId: row.clientId)
        ..category = row.expense!.category
        ..amount.text = editNumber(formats, row.totalAmount)
        ..label.text = row.expense!.label
        ..reading.text = editNumber(formats, row.enteredValue)
        ..note.text = row.notes;
      return;
    }
    _choose(
      ref.read(chosenVehicleProvider) ??
          lastUsedVehicle(widget.account, ref.read(vehiclesProvider), logged: ref.read(lastLoggedProvider).value)!,
    );
  }

  void _choose(Vehicle vehicle) {
    _vehicle = vehicle;
    final key = (_account, vehicle.id);
    _draft = _pending.putIfAbsent(key, () => _Draft(_now(), widget.garage.currency, ref.read(formatsProvider)));
    for (final file in _draft.files) {
      _shown[file.clientId] = file;
    }
    _picking = false;
    _problem = null;
    _warning = null;
  }

  void _leaveDraft() {
    if (_draft.empty) _pending.remove((_account, _vehicle.id));
    for (final file in _draft.files) {
      _shown.remove(file.clientId);
    }
  }

  @override
  void dispose() {
    _settling?.cancel();
    if (widget.edit == null) {
      _leaveDraft();
    } else {
      for (final field in [_draft.amount, _draft.label, _draft.reading, _draft.note]) {
        field.dispose();
      }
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
      _draft.changedTime = true;
      _draft.at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      _warning = null;
      _problem = null;
    });
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft.busy || (_settling?.isActive ?? false)) return;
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
    final entry = NewExpense(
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
      _problem = null;
    });
    final String id;
    try {
      id = await (widget.edit?.save(ref, entry) ?? store.addRecord(entry, List.of(draft.files)));
    } on Object catch (error) {
      draft.busy = false;
      if (mounted) {
        fail(
          widget.edit != null
              ? changeProblem(error, strings)
              : error is StorageUnavailable
              ? strings.storageUnavailable
              : strings.expenseFailed,
        );
      }
      return;
    }
    if (widget.edit == null) _pending.remove((account, entry.vehicleId));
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
    final problem = _problem ?? (timeline.error is StorageUnavailable ? s.storageUnavailable : null);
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
          if (warning != null || problem != null) const SizedBox(height: Space.sm),
          ActionButton(
            label: draft.busy
                ? s.saving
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
        if (widget.edit?.draft != null) Notice(s.reviewNotice, tone: NoticeTone.warning),
        if (available)
          TargetVehicle(
            _vehicle,
            open: widget.edit == null && active.length > 1 ? _picking : null,
            onPressed: () {
              if (!draft.busy) setState(() => _picking = !_picking);
            },
          )
        else
          FieldProblem(s.vehicleMissing),
        if (widget.edit == null && (_picking || !available))
          for (final other in active)
            VehicleRow(
              other,
              selected: other.id == _vehicle.id,
              trailing: other.id == _vehicle.id ? SignalIcons.check : null,
              onPressed: () => setState(() {
                if (draft.busy) return;
                _leaveDraft();
                _choose(other);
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
                    draft.label.text = choice.label;
                  }),
                  child: Text(choice.title(s), style: sans(15, color: signal.action)),
                ),
            ],
          ),
        ],
        gap,
        Text(s.expenseCategory, style: sans(15, color: signal.ink)),
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(
            color: signal.panel,
            borderRadius: Radii.control,
            border: Border.all(color: signal.muted),
          ),
          child: DropdownButton<ExpenseCategory>(
            isExpanded: true,
            value: draft.category,
            itemHeight: null,
            underline: const SizedBox.shrink(),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            dropdownColor: signal.panel,
            style: sans(17, color: signal.ink),
            items: [
              for (final category in ExpenseCategory.values)
                DropdownMenuItem(value: category, child: Text(category.nameIn(s))),
            ],
            onChanged: (category) => setState(() => draft.category = category!),
          ),
        ),
        gap,
        LabelledField(label: s.expenseLabel, controller: draft.label),
        gap,
        DateField(label: s.dateAndTime, value: formats.moment(draft.at), onPressed: _pickTime),
        gap,
        LabelledField(
          label: '${s.expenseReading} · ${formats.distanceUnit}',
          controller: draft.reading,
          keyboard: number,
          onChanged: () => setState(() => _warning = null),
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
