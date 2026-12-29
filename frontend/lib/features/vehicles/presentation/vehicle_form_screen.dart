import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/silhouette.dart';
import '../../../app/design/well.dart';
import '../../../app/platform/page.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../garage/data/garage_repository.dart';
import '../domain/vehicle_choice.dart';
import '../domain/vehicle_draft.dart';
import '../domain/vehicles.dart';
import 'vehicle_art.dart';
import 'vehicles_state.dart';

const _maxPhotoBytes = 15 * 1024 * 1024;

/// Adds or edits a vehicle on the full screen, without the bar. Three answers are enough to save.
class VehicleFormScreen extends ConsumerWidget {
  const VehicleFormScreen({super.key, required this.state, this.vehicleId});
  final GoRouterState state;

  /// Null for a new vehicle.
  final String? vehicleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The router is already on its way to the sign-in screen.
    if (ref.watch(accountIdProvider) == null) return ColoredBox(color: Signal.of(context).surface);
    // Also keeps the list alive for a form that was opened by its address.
    final list = ref.watch(vehicleListProvider);
    final id = vehicleId;
    if (id == null) return _VehicleForm(state: state);
    final vehicle = list.value?.where((vehicle) => vehicle.id == id).firstOrNull;
    if (vehicle != null) return _VehicleForm(state: state, vehicle: vehicle);
    return _FormFrame(
      title: Strings.of(context).editVehicle,
      onClose: () => closeForm(context, state, Routes.vehicles),
      children: [VehicleFinder(vehicleId: id, builder: (_) => const SizedBox.shrink())],
    );
  }
}

class _FormFrame extends StatelessWidget {
  const _FormFrame({required this.title, required this.onClose, required this.children, this.action});
  final String title;
  final VoidCallback onClose;
  final List<Widget> children;
  final Widget? action;

  static Widget _column(Widget child) => Center(
    heightFactor: 1,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: child),
  );

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.xs, Space.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: sans(20, weight: FontWeight.w600, height: 1.2, color: signal.ink),
                      ),
                    ),
                  ),
                  RoundButton(icon: SignalIcons.close, label: Strings.of(context).close, onPressed: onClose),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.xs,
                  Space.lg,
                  20 + (action == null ? MediaQuery.paddingOf(context).bottom : 0),
                ),
                child: _column(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
              ),
            ),
            // Stays above the keyboard, so saving never needs a scroll.
            if (action case final action?)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: signal.nav,
                  border: Border(top: BorderSide(color: signal.line)),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(Space.lg, 10, Space.lg, Space.md + MediaQuery.paddingOf(context).bottom),
                  child: _column(action),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

enum _Section { photo, specifications, ownership, notes }

class _VehicleForm extends ConsumerStatefulWidget {
  const _VehicleForm({required this.state, this.vehicle});
  final GoRouterState state;
  final Vehicle? vehicle;

  @override
  ConsumerState<_VehicleForm> createState() => _VehicleFormState();
}

class _VehicleFormState extends ConsumerState<_VehicleForm> {
  late VehicleDraft _draft;
  late bool _restored;
  late final String _account = ref.read(accountIdProvider)!;
  late final Map<String, VehicleDraft> _drafts = ref.read(vehicleDraftsProvider);
  final _open = <_Section>{};
  final _spots = <String, GlobalKey>{};
  Map<String, Problem> _problems = const {};
  Problem? _message;
  bool _busy = false;

  bool get _isNew => widget.vehicle == null;

  /// Text in a draft follows the language and units it was typed in.
  late final String _key = [
    _account,
    widget.vehicle?.id ?? 'new',
    ref.read(languageProvider),
    ref.read(unitsProvider).distance.name,
    ref.read(unitsProvider).volume.name,
  ].join('/');

  @override
  void initState() {
    super.initState();
    final kept = _drafts[_key];
    _restored = kept != null && kept.isChanged;
    _begin(_restored ? kept! : null);
  }

  void _begin(VehicleDraft? kept) {
    _draft = _drafts[_key] = kept ?? VehicleDraft(ref.read(formatsProvider), base: widget.vehicle);
    String text(VehicleField field) => _draft.text[field]!.text;
    // Details that exist are in view. The rest waits until it is wanted.
    _open
      ..clear()
      ..addAll({
        if (_draft.photo != null || _draft.base?.photoVersion != null) _Section.photo,
        if (_specifications.any((field) => text(field).isNotEmpty)) _Section.specifications,
        if (_ownership.any((field) => text(field).isNotEmpty)) _Section.ownership,
        if (text(VehicleField.notes).isNotEmpty) _Section.notes,
      });
  }

  static const _specifications = {
    VehicleField.make,
    VehicleField.model,
    VehicleField.year,
    VehicleField.licensePlate,
    VehicleField.vin,
    VehicleField.fuelTank,
    VehicleField.battery,
  };
  static const _ownership = {
    VehicleField.purchasedAt,
    VehicleField.purchasePrice,
    VehicleField.purchaseOdometer,
    VehicleField.soldAt,
    VehicleField.salePrice,
    VehicleField.saleOdometer,
  };

  void _close() => closeForm(context, widget.state, _isNew ? Routes.vehicles : Routes.vehicle(widget.vehicle!.id));

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final problems = _draft.problems();
    if (problems.isNotEmpty) return _show(problems, (strings) => strings.checkFields);
    setState(() {
      _busy = true;
      _problems = const {};
      _message = null;
    });
    final vehicles = ref.read(garageVehiclesProvider(_account).notifier);
    var detailsSaved = false;
    try {
      if (_draft.base == null) {
        _draft.base = await vehicles.create(_draft.submissionId, _draft.changes());
        // From here on this is an edit, so the next new vehicle starts empty.
        _drafts.remove(_key);
      }
      // An earlier try may have added the vehicle before some of these entries changed.
      final changes = _draft.changes();
      if (changes.isNotEmpty) _draft.base = await vehicles.edit(_draft.base!, changes);
      detailsSaved = true;
      if (_draft.photo case final photo?) {
        _draft.base = await vehicles.replacePhoto(_draft.base!, photo);
      } else if (_draft.photoRemoved) {
        _draft.base = await vehicles.removePhoto(_draft.base!);
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      _busy = false;
      final photoProblem = switch (failure.code) {
        ApiFailure.photoTooLarge => (Strings strings) => strings.photoTooLarge,
        ApiFailure.invalidPhoto => (Strings strings) => strings.photoInvalid,
        _ => null,
      };
      return _show(
        {for (final field in failure.fields) field: (strings) => strings.valueRefused, 'photo': ?photoProblem},
        (strings) => switch (failure) {
          _ when detailsSaved => strings.photoNotSaved,
          ApiFailure(code: ApiFailure.unreachable) => strings.saveUnreachable,
          ApiFailure(fields: final fields) when fields.isNotEmpty => strings.checkFields,
          _ => strings.saveFailed,
        },
      );
    }
    _drafts.remove(_key);
    if (!mounted) return;
    if (!_isNew) return _close();
    // The new vehicle's dashboard comes next.
    ref.read(vehicleChoiceProvider.notifier).choose(_draft.base!.id);
    openedFrom(widget.state) == Routes.home
        ? closeForm(context, widget.state, Routes.home)
        : Router.neglect(context, () => context.go(Routes.home));
  }

  /// Mark what needs attention, open the sections that hide it and scroll to the first.
  void _show(Map<String, Problem> problems, Problem message) {
    setState(() {
      _problems = problems;
      _message = message;
      _open.addAll({
        if (problems.containsKey('photo')) _Section.photo,
        if (_specifications.any((field) => problems.containsKey(field.key))) _Section.specifications,
        if (_ownership.any((field) => problems.containsKey(field.key))) _Section.ownership,
        if (problems.containsKey(VehicleField.notes.key)) _Section.notes,
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final spots = [for (final name in problems.keys) ?_spots[name]?.currentContext];
      double top(BuildContext spot) => (spot.findRenderObject()! as RenderBox).localToGlobal(Offset.zero).dy;
      spots.sort((a, b) => top(a).compareTo(top(b)));
      if (spots.firstOrNull case final first?) {
        Scrollable.ensureVisible(first, alignment: .1, duration: Motion.of(first, Motion.sheet));
      }
    });
  }

  /// Take an answer for [name]. What was wrong with the previous one no longer applies.
  void _change(String name, VoidCallback apply) => setState(() {
    apply();
    if (!_problems.containsKey(name)) return;
    _problems = {..._problems}..remove(name);
    if (_problems.isEmpty) _message = null;
  });

  Future<void> _pickPhoto() async {
    try {
      final picked = await pickPhoto(maxBytes: _maxPhotoBytes);
      if (!mounted || picked == null) return;
      setState(() {
        final bytes = picked.bytes;
        _problems = {..._problems}..remove('photo');
        if (bytes == null) {
          _problems['photo'] = (strings) => strings.photoTooLarge;
        } else {
          _draft
            ..photo = bytes
            ..photoRemoved = false;
        }
      });
    } on Object {
      if (mounted) setState(() => _problems = {..._problems, 'photo': (strings) => strings.photoInvalid});
    }
  }

  Future<void> _pickDate(VehicleField field) async {
    final controller = _draft.text[field]!;
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(controller.text) ?? now,
      firstDate: DateTime(1885),
      lastDate: DateTime(now.year + 5, 12, 31),
    );
    if (picked != null && mounted) {
      _change(field.key, () => controller.text = isoDay(picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final currency = ref.watch(personalGarageProvider(_account)).value?.currency;
    final formats = ref.watch(formatsProvider);
    String priced(String label) => currency == null ? label : strings.inUnit(label, currency);
    const gap = SizedBox(height: Space.lg);

    return _FormFrame(
      title: _isNew ? strings.newVehicle : strings.editVehicle,
      onClose: _close,
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_message case final message?) ...[
            Notice(message(strings), tone: NoticeTone.problem),
            const SizedBox(height: 10),
          ],
          ActionButton(
            label: _busy
                ? strings.saving
                : _isNew
                ? strings.saveVehicle
                : strings.saveChanges,
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
      children: [
        if (_restored) ...[
          Notice(strings.draftRestored, tone: NoticeTone.information),
          const SizedBox(height: Space.sm),
          ActionButton(
            label: strings.startOver,
            style: ActionStyle.outlined,
            onPressed: () => setState(() {
              _restored = false;
              _problems = const {};
              _message = null;
              _begin(null);
            }),
          ),
          gap,
        ],
        _field(VehicleField.name, strings.name, capitalization: TextCapitalization.words),
        gap,
        KeyedSubtree(
          key: _spot(VehicleDraft.classKey),
          child: ChoiceGrid<VehicleClass>(
            label: strings.vehicleClass,
            selected: _draft.vehicleClass,
            problem: _problems[VehicleDraft.classKey]?.call(strings),
            onSelected: (value) => _change(VehicleDraft.classKey, () => _draft.vehicleClass = value),
            options: {
              for (final value in VehicleClass.values)
                value: (_, _) => Column(
                  spacing: Space.xs,
                  children: [
                    SizedBox(
                      height: 48,
                      child: FittedBox(child: SizedBox(width: 105, child: SilhouetteArt(value.silhouette))),
                    ),
                    Text(value.label(strings), textAlign: TextAlign.center),
                  ],
                ),
            },
          ),
        ),
        gap,
        KeyedSubtree(
          key: _spot(VehicleDraft.powertrainKey),
          child: ChoiceGrid<Powertrain>(
            label: strings.powertrain,
            selected: _draft.powertrain,
            problem: _problems[VehicleDraft.powertrainKey]?.call(strings),
            onSelected: (value) => _change(VehicleDraft.powertrainKey, () => _draft.powertrain = value),
            options: {
              for (final value in Powertrain.values)
                value: (context, on) => Row(
                  spacing: 6,
                  children: [
                    for (final icon in value.icons)
                      SignalIcon(icon, size: 18, color: on ? Signal.of(context).action : Signal.of(context).muted),
                    Expanded(child: Text(value.label(strings))),
                  ],
                ),
            },
          ),
        ),
        const SizedBox(height: Space.xl),
        _section(_Section.photo, strings.photo, strings.photoHint, () => [_photo(strings)]),
        _section(
          _Section.specifications,
          strings.specifications,
          strings.specificationsHint,
          () => [
            _pair(
              _field(VehicleField.make, strings.make, capitalization: TextCapitalization.words),
              _field(VehicleField.model, strings.model, capitalization: TextCapitalization.words),
            ),
            _pair(
              _field(VehicleField.year, strings.year, keyboard: TextInputType.number),
              _field(VehicleField.licensePlate, strings.licensePlate, capitalization: TextCapitalization.characters),
            ),
            _field(VehicleField.vin, strings.vin, capitalization: TextCapitalization.characters),
            if (_draft.showsFuelTank)
              _field(VehicleField.fuelTank, strings.inUnit(strings.fuelTank, formats.volumeUnit), keyboard: _decimal),
            if (_draft.showsBattery)
              _field(VehicleField.battery, strings.inUnit(strings.batteryCapacity, 'kWh'), keyboard: _decimal),
          ],
        ),
        _section(
          _Section.ownership,
          strings.ownership,
          strings.ownershipHint,
          () => [
            _pair(
              _date(VehicleField.purchasedAt, strings.purchaseDate),
              _field(VehicleField.purchasePrice, priced(strings.purchasePrice), keyboard: _decimal),
            ),
            _field(
              VehicleField.purchaseOdometer,
              strings.inUnit(strings.purchaseOdometer, formats.distanceUnit),
              keyboard: _decimal,
            ),
            _pair(
              _date(VehicleField.soldAt, strings.saleDate),
              _field(VehicleField.salePrice, priced(strings.salePrice), keyboard: _decimal),
            ),
            _field(
              VehicleField.saleOdometer,
              strings.inUnit(strings.saleOdometer, formats.distanceUnit),
              keyboard: _decimal,
            ),
          ],
        ),
        _section(
          _Section.notes,
          strings.notes,
          strings.noteHint,
          () => [_field(VehicleField.notes, strings.notes, lines: 4, capitalization: TextCapitalization.sentences)],
        ),
        SizedBox(height: 1, child: ColoredBox(color: Signal.of(context).line)),
      ],
    );
  }

  static const _decimal = TextInputType.numberWithOptions(decimal: true);

  GlobalKey _spot(String name) => _spots[name] ??= GlobalKey();

  Widget _field(
    VehicleField field,
    String label, {
    TextInputType? keyboard,
    TextCapitalization capitalization = TextCapitalization.none,
    int lines = 1,
  }) => LabelledField(
    key: _spot(field.key),
    label: label,
    controller: _draft.text[field]!,
    keyboard: keyboard,
    capitalization: capitalization,
    lines: lines,
    problem: _problems[field.key]?.call(Strings.of(context)),
    onChanged: _problems.containsKey(field.key) ? () => _change(field.key, () {}) : null,
  );

  Widget _date(VehicleField field, String label) {
    final value = _draft.text[field]!.text;
    return DateField(
      key: _spot(field.key),
      label: label,
      value: value.isEmpty ? null : ref.watch(formatsProvider).date(value),
      problem: _problems[field.key]?.call(Strings.of(context)),
      onPressed: () => _pickDate(field),
      onClear: () => _change(field.key, _draft.text[field]!.clear),
    );
  }

  /// Two short fields side by side where both labels have room.
  Widget _pair(Widget first, Widget second) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < MediaQuery.textScalerOf(context).scale(310)
        ? Column(spacing: Space.lg, crossAxisAlignment: CrossAxisAlignment.stretch, children: [first, second])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Space.md,
            children: [
              Expanded(child: first),
              Expanded(child: second),
            ],
          ),
  );

  Widget _section(_Section section, String title, String hint, List<Widget> Function() fields) {
    final open = _open.contains(section);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Disclosure(
          title: title,
          hint: hint,
          open: open,
          onPressed: () => setState(() => open ? _open.remove(section) : _open.add(section)),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 20),
            child: Column(spacing: Space.lg, crossAxisAlignment: CrossAxisAlignment.stretch, children: fields()),
          ),
      ],
    );
  }

  Widget _photo(Strings strings) {
    final picked = _draft.photo;
    final saved = _draft.photoRemoved || _draft.base?.photoVersion == null ? null : _draft.base;
    final silhouette = Center(
      child: SizedBox(width: 200, child: SilhouetteArt((_draft.vehicleClass ?? VehicleClass.car).silhouette)),
    );
    final has = picked != null || saved != null;
    return Column(
      key: _spot('photo'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Well(
          child: SizedBox(
            height: 170,
            child: ClipRRect(
              borderRadius: Radii.well,
              child: ExcludeSemantics(
                child: picked != null
                    ? Image.memory(
                        picked,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        errorBuilder: (_, _, _) => silhouette,
                      )
                    : saved != null
                    ? VehiclePicture(saved, silhouetteWidth: 200)
                    : silhouette,
              ),
            ),
          ),
        ),
        FieldProblem(_problems['photo']?.call(strings)),
        const SizedBox(height: 10),
        ActionButton(
          label: has ? strings.replacePhoto : strings.addPhoto,
          icon: SignalIcons.camera,
          style: ActionStyle.outlined,
          onPressed: _pickPhoto,
        ),
        if (has) ...[
          const SizedBox(height: 10),
          ActionButton(
            label: strings.removePhoto,
            style: ActionStyle.outlined,
            onPressed: () => setState(() {
              _problems = {..._problems}..remove('photo');
              _draft
                ..photo = null
                ..photoRemoved = _draft.base?.photoVersion != null;
            }),
          ),
        ],
      ],
    );
  }
}
