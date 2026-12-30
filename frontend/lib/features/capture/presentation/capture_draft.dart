import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../app/design/controls.dart';
import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/clock.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/l10n/units.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../history/domain/corrections.dart';
import '../../history/domain/timeline.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../domain/charging.dart';
import '../domain/maintenance.dart';

/// Keep raw inputs, including invalid and partially typed numbers. No validation or submission here.
class CaptureDraft {
  CaptureDraft({
    required this.vehicle,
    required this.type,
    required this.store,
    required this.changeVehicle,
    required this.report,
    required this.values,
    required this.restored,
    required this.reset,
    required this.unreadable,
  }) : failed = unreadable;
  final Vehicle vehicle;
  final RecordType type;
  final LocalStore store;
  final ValueChanged<Vehicle> changeVehicle;
  final VoidCallback report;
  final bool restored;
  final VoidCallback reset;
  final Map<String, Object?> values;
  String get id => '${vehicle.id}:${type.value}';
  String get clientId => values['clientId']! as String;
  String get currency => values['currency']! as String;
  DateTime get at => DateTime.parse(values['at']! as String).toLocal();
  Formats get formats => Formats(
    values['language']! as String,
    Units(
      distance: DistanceUnit.values.byName(values['distance']! as String),
      volume: VolumeUnit.values.byName(values['volumeUnit']! as String),
    ),
  );
  // A read failure must not turn subsequent typing into an overwrite of unseen work.
  final bool unreadable;
  String? get completedId => unreadable ? null : id;
  bool failed = false;
  bool saving = false;

  static Map<String, Object?> initial(Formats f, String currency, DateTime now) => {
    'clientId': const Uuid().v4(),
    'currency': currency,
    'at': now.toUtc().toIso8601String(),
    'language': f.language,
    'distance': f.units.distance.name,
    'volumeUnit': f.units.volume.name,
  };

  /// Allow-list suggestions. Session measurements, meter events, links and receipts belong to the original.
  static Map<String, Object?> repeat(LocalRecord row, Formats f, String currency, DateTime now) {
    final sameCurrency = row.currency.isEmpty || row.currency == currency;
    return {
      ...initial(f, currency, now),
      // Completing a reminder belongs to the original too. One that fits is offered, never chosen.
      'repeated': true,
      if (row.expense case final expense?) ...{
        'category': expense.category.name,
        'label': expense.label,
        if (sameCurrency) 'amount': editNumber(f, row.totalAmount),
      },
      if (row.fuel case final fuel?) ...{'grade': fuel.grade, 'station': fuel.station},
      if (row.session case final session?) ...{
        'location': session.location.name,
        'current': session.current?.name,
        if (sameCurrency) 'tariff': editNumber(f, session.tariffPerKwh),
      },
      if (row.visit case final visit?) ...{
        'category': visit.category.name,
        'work': row.description,
        'workshop': visit.workshop,
        'tags': visit.tags?.join(', ') ?? '',
        'tasks': [
          for (final task in visit.items ?? const <WorkItem>[]) {'description': task.description, 'amount': ''},
        ],
      },
      if (row.note case final note?) ...{'notes': row.notes, 'tags': note.tags?.join(', ') ?? ''},
    };
  }

  /// What a reminder already says about the work or payment that completes it. All of it can change.
  static Map<String, Object?> complete(Reminder reminder, Formats f, String currency, DateTime now) => {
    ...initial(f, currency, now),
    'completes': {reminder.id: true},
    if (reminder.payment case final payment?) ...{
      'category': payment.category.name,
      'label': payment.label,
      if (payment.currency == currency) 'amount': editNumber(f, payment.totalAmount),
    } else
      'work': reminder.title,
  };

  void bind(Map<String, TextEditingController> fields) {
    for (final MapEntry(:key, value: field) in fields.entries) {
      if (values[key] case final String raw) field.text = raw;
      var previous = field.text;
      field.addListener(() {
        if (previous == field.text) return;
        previous = field.text;
        put(key, field.text);
      });
    }
  }

  List<NewFile> get files => [
    for (final file in (values['files'] as List<Object?>? ?? []).cast<Map<String, Object?>>())
      NewFile(
        name: file['name']! as String,
        kind: AttachmentKind.values.byName(file['kind']! as String),
        bytes: base64Decode(file['bytes']! as String),
      ),
  ];

  void attach(List<NewFile> files) => put('files', [
    for (final file in files) {'name': file.name, 'kind': file.kind.name, 'bytes': base64Encode(file.bytes)},
  ]);

  void put(String key, Object? value) {
    if (saving || unreadable) return;
    values[key] = value;
    unawaited(_persist(Map.of(values)));
  }

  Future<void> _persist(Map<String, Object?> snapshot) async {
    try {
      await store.saveDraft(vehicle.garageId, id, snapshot);
      if (failed) {
        failed = false;
        report();
      }
    } on Object {
      if (!failed) {
        failed = true;
        report();
      }
    }
  }
}

/// Recreate all controllers on a vehicle change. Never let a late read populate a different form.
class CaptureHost extends ConsumerStatefulWidget {
  const CaptureHost({
    required super.key,
    required this.account,
    required this.active,
    required this.type,
    required this.currency,
    required this.target,
    this.resumed = false,
    required this.builder,
  });
  final String account, currency;
  final String? target;

  /// Whether the draft for [target] was here before, and was not made on the way to this form.
  final bool resumed;
  final List<Vehicle> active;
  final RecordType type;
  final Widget Function(CaptureDraft) builder;
  @override
  ConsumerState<CaptureHost> createState() => _CaptureHostState();
}

class _CaptureHostState extends ConsumerState<CaptureHost> {
  CaptureDraft? _draft;
  @override
  void initState() {
    super.initState();
    final id = widget.target ?? ref.read(chosenVehicleProvider)?.id;
    _choose(
      widget.active.where((v) => v.id == id).firstOrNull ??
          lastUsedVehicle(widget.account, widget.active, logged: ref.read(lastLoggedProvider).value)!,
    );
  }

  Future<void> _choose(Vehicle vehicle) async {
    if (_draft?.vehicle.id == vehicle.id) return;
    if (_draft != null) setState(() => _draft = null);
    final store = ref.read(localStoreProvider(widget.account));
    final type = widget.type;
    Map<String, Object?>? values;
    var failed = false;
    try {
      values = await store.draft(vehicle.garageId, '${vehicle.id}:${type.value}');
    } on Object {
      failed = true;
    }
    if (!mounted) return;
    final draft = CaptureDraft(
      vehicle: vehicle,
      type: type,
      store: store,
      changeVehicle: _choose,
      report: () {
        if (mounted && _draft?.vehicle.id == vehicle.id) setState(() {});
      },
      values: values ?? CaptureDraft.initial(ref.read(formatsProvider), widget.currency, ref.read(clockProvider)()),
      restored: values != null && (vehicle.id != widget.target || widget.resumed),
      reset: () => _reset(vehicle),
      unreadable: failed,
    );
    setState(() => _draft = draft);
  }

  Future<void> _reset(Vehicle vehicle) async {
    final current = _draft!;
    if (current.saving) return;
    setState(() => current.saving = true);
    try {
      await current.store.discardDraft(vehicle.garageId, current.id);
      if (!mounted || _draft != current) return;
      setState(() => _draft = null);
      await _choose(vehicle);
    } on Object {
      current.saving = false;
      if (mounted) setState(() => current.failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(localStoreProvider(widget.account));
    final draft = _draft;
    return draft == null ? const SizedBox.shrink() : KeyedSubtree(key: ObjectKey(draft), child: widget.builder(draft));
  }
}

class ResumeNotice extends StatelessWidget {
  const ResumeNotice(this.draft, {super.key});
  final CaptureDraft draft;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Notice(s.draftRestored, tone: NoticeTone.information),
        TextButton(
          onPressed: draft.saving
              ? null
              : () async {
                  final discard = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(s.discardCapture),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
                        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(s.startOver)),
                      ],
                    ),
                  );
                  if (discard == true && context.mounted) draft.reset();
                },
          child: Text(s.startOver),
        ),
      ],
    );
  }
}
