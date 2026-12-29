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
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_store.dart';
import '../../attachments/domain/attachments.dart';
import '../../attachments/presentation/add_files.dart';
import '../../attachments/presentation/file_row.dart';
import '../../history/domain/timeline.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import 'reading_field.dart';
import 'saved_notice.dart';
import 'target_vehicle.dart';

/// Records what an odometer shows. Saving needs this device's storage and nothing else.
class ReadingFormScreen extends ConsumerWidget {
  const ReadingFormScreen({super.key, required this.state});
  final GoRouterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The router is already on its way to the sign-in screen.
    if (ref.watch(accountIdProvider) == null) return ColoredBox(color: Signal.of(context).surface);
    final strings = Strings.of(context);
    final active = ref.watch(vehiclesProvider);
    if (active.isNotEmpty) return _ReadingForm(state: state);
    return FormFrame(
      title: strings.odometerReading,
      onClose: () => closeForm(context, state, beneathSheet(state)),
      children: [
        if (!ref.watch(vehicleListProvider).hasValue)
          const VehiclesNotReady()
        else ...[
          Text(strings.addNeedsVehicle, style: sans(15, color: Signal.of(context).muted)),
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
  const _ReadingForm({required this.state});
  final GoRouterState state;

  @override
  ConsumerState<_ReadingForm> createState() => _ReadingFormState();
}

class _ReadingFormState extends ConsumerState<_ReadingForm> {
  final _value = TextEditingController(), _note = TextEditingController();

  /// Kept across failed saves, so trying again can never add a second reading.
  final _clientId = const Uuid().v4();
  late DateTime _at = _now();

  /// Fixed when the form opens. A change elsewhere must not move the reading to another vehicle.
  late String? _vehicleId = _suggested()?.id;
  late bool _picking = _vehicleId == null;
  bool _busy = false;
  _Problem? _valueProblem, _timeProblem, _message;
  List<NewFile> _files = const [];

  /// Where the page that shows a file finds the ones that are only in this form.
  late final Map<String, NewFile> _shown = ref.read(unsavedFilesProvider);

  DateTime _now() => ref.read(clockProvider)();

  Vehicle? _suggested() =>
      ref.read(chosenVehicleProvider) ??
      lastUsedVehicle(ref.read(vehiclesProvider), logged: ref.read(lastLoggedProvider).value);

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    for (final file in _files) {
      _shown.remove(file.clientId);
    }
    super.dispose();
  }

  void _close() => closeForm(context, widget.state, beneathSheet(widget.state));

  void _attach(List<NewFile> files) => setState(() {
    _files = [..._files, ...files];
    _shown.addAll({for (final file in files) file.clientId: file});
  });

  void _detach(NewFile file) => setState(() {
    _files = [..._files.where((other) => other != file)];
    _shown.remove(file.clientId);
  });

  Future<void> _save(Vehicle? vehicle) async {
    if (_busy) return;
    final formats = ref.read(formatsProvider);
    final value = formats.read(_value.text);
    setState(() {
      _message = null;
      _picking = vehicle == null;
      _valueProblem = _check(value);
      _timeProblem = _at.isAfter(_now()) ? (strings, _) => strings.inFuture : null;
    });
    if (vehicle == null || value == null || _valueProblem != null || _timeProblem != null) return;
    setState(() => _busy = true);

    // Leaving the form must not stop what follows a save.
    final account = ref.read(accountIdProvider)!;
    final store = ref.read(attachmentStoreProvider(account));
    final files = _files;
    final sync = ref.read(syncProvider(account).notifier);
    final messenger = ScaffoldMessenger.of(context);
    final String savedAs;
    try {
      savedAs = await store.addReading(
        NewReading(
          clientId: _clientId,
          garageId: vehicle.garageId,
          vehicleId: vehicle.id,
          occurredAt: _at,
          value: value,
          unit: formats.units.distance,
          km: formats.readingToKm(value),
          notes: _note.text.trim(),
        ),
        files,
      );
    } on Object catch (error) {
      if (!mounted) return;
      return setState(() {
        _busy = false;
        _message = error is StorageUnavailable
            ? (strings, _) => strings.storageUnavailable
            : (strings, _) => files.isEmpty ? strings.notSavedHere : strings.notSavedWithFiles;
      });
    }
    // It is in storage. Nothing below may claim otherwise.
    rememberVehicle(vehicle.id);
    if (messenger.mounted) confirmSaved(messenger, savedAs);
    if (mounted) _close();
    unawaited(sync.sync(pull: false));
  }

  _Problem? _check(Decimal? value) {
    if (_value.text.trim().isEmpty) return (strings, _) => strings.readingMissing;
    if (value == null || value.scale > 1) {
      return (strings, formats) => strings.numberInvalid(formats.write(Decimal.parse('18742.5')));
    }
    if (value > Formats.largestReading) {
      return (strings, formats) => strings.readingTooLarge(formats.write(Formats.largestReading));
    }
    return null;
  }

  Future<void> _pickTime() async {
    final day = await showDatePicker(context: context, initialDate: _at, firstDate: DateTime(1885), lastDate: _now());
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (time == null || !mounted) return;
    setState(() {
      _at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      _timeProblem = _at.isAfter(_now()) ? (strings, _) => strings.inFuture : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final active = ref.watch(vehiclesProvider);
    final vehicle = active.where((vehicle) => vehicle.id == _vehicleId).firstOrNull;
    final picking = _picking || vehicle == null;
    // Say so before anything is typed. A failed save has its own message.
    final unavailable = ref.watch(timelineProvider).error is StorageUnavailable;
    // The page underneath is asleep, and with it everything only it uses.
    if (ref.watch(accountIdProvider) case final account?) ref.watch(syncProvider(account).select((_) => null));
    final message = _message?.call(strings, formats) ?? (unavailable ? strings.storageUnavailable : null);
    const gap = SizedBox(height: Space.lg);
    return FormFrame(
      title: strings.odometerReading,
      onClose: _close,
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null) ...[Notice(message, tone: NoticeTone.problem), const SizedBox(height: 10)],
          ActionButton(
            label: _busy ? strings.saving : strings.saveReading,
            onPressed: _busy ? null : () => _save(vehicle),
          ),
        ],
      ),
      children: [
        if (vehicle != null)
          TargetVehicle(
            vehicle,
            open: active.length > 1 ? picking : null,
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
                _vehicleId = other.id;
                _picking = false;
              }),
            ),
        ],
        gap,
        ReadingField(
          label: strings.reading,
          unit: formats.distanceUnit,
          controller: _value,
          problem: _valueProblem?.call(strings, formats),
          onChanged: _valueProblem == null ? null : () => setState(() => _valueProblem = null),
          onSubmitted: () => _save(vehicle),
        ),
        gap,
        DateField(
          label: strings.dateAndTime,
          value: formats.moment(_at),
          problem: _timeProblem?.call(strings, formats),
          onPressed: _pickTime,
        ),
        gap,
        LabelledField(
          label: strings.noteOptional,
          controller: _note,
          lines: 3,
          capitalization: TextCapitalization.sentences,
        ),
        gap,
        Text(
          strings.filesOptional,
          style: sans(15, weight: FontWeight.w500, color: Signal.of(context).ink),
        ),
        const SizedBox(height: Space.xs),
        Text(strings.filesHint, style: sans(14, color: Signal.of(context).muted)),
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
    );
  }
}
