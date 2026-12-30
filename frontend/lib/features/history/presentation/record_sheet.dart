import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/clock.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/sync/record_api.dart';
import '../../attachments/presentation/attached_files.dart';
import '../../capture/domain/charging.dart';
import '../../capture/domain/expense.dart';
import '../../capture/domain/maintenance.dart';
import '../../capture/presentation/capture_draft.dart';
import '../../garage/data/garage_repository.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/corrections.dart';
import '../domain/related_record.dart';
import '../domain/timeline.dart';
import 'fuel_summary.dart';

/// One record and the files kept with it.
class RecordSheet extends ConsumerWidget {
  const RecordSheet({super.key, required this.state});
  final GoRouterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final formats = ref.watch(formatsProvider);
    final timeline = ref.watch(timelineProvider);
    final id = state.uri.queryParameters['record'];
    final current = timeline.value?.where((record) => record.clientId == id).firstOrNull;
    final draft = ref.watch(correctionsProvider).value?[id];
    final record = current ?? draft;
    final vehicle = ref
        .watch(vehicleListProvider)
        .value
        ?.where((Vehicle vehicle) => vehicle.id == record?.vehicleId)
        .firstOrNull;
    final visit = record?.visit;
    return SheetFrame(
      state: state,
      title: (strings) => record?.noteJson != null
          ? strings.note
          : record?.chargingJson != null
          ? strings.charging
          : record?.fuelJson != null
          ? strings.fuel
          : visit == null
          ? record?.expense?.title(strings) ?? strings.odometerReading
          : visitKind(visit.category, strings),
      builder: (context, strings, close) {
        if (record == null) {
          return [
            timeline.isLoading
                ? Text(strings.openingRecords, style: sans(15, color: signal.muted))
                : Notice(strings.recordGone, tone: NoticeTone.information),
          ];
        }
        final odometer = record.odometer(formats);
        final note = record.note;
        final related = note?.relatedId == null
            ? null
            : timeline.value
                  ?.where(
                    (row) =>
                        row.garageId == record.garageId &&
                        row.vehicleId == record.vehicleId &&
                        row.serverId == note!.relatedId,
                  )
                  .firstOrNull;
        return [
          if (current == null) Notice(strings.editOrphan, tone: NoticeTone.warning),
          if (record.chargingJson != null)
            Text(record.sessionSummary(strings, formats, detailed: true), style: sans(16, color: signal.ink)),
          if (record.fuel case final fuel?)
            Text(fuelSummary(record, fuel, strings, formats, detailed: true), style: sans(17, color: signal.ink)),
          if (visit != null) ...[
            Text(record.description, style: sans(20, color: signal.ink)),
            Text(record.visitPrice(strings, formats), style: reading(26, color: signal.ink)),
            if (visit.workshop.isNotEmpty) Text(visit.workshop, style: sans(16, color: signal.ink)),
            for (final item in visit.items ?? const <WorkItem>[])
              Text(
                [
                  item.description,
                  if (item.amount != null) visitMoney(Decimal.parse(item.amount!), record.currency, formats),
                ].join(' · '),
                style: sans(15, color: signal.ink),
              ),
            if (visit.tags?.isNotEmpty ?? false) Text(visit.tags!.join(', '), style: sans(14, color: signal.muted)),
          ],
          if (record.expense != null) Text(record.paid(formats), style: reading(30, color: signal.ink)),
          if (odometer != null) Text(formats.odometerText(odometer), style: reading(30, color: signal.ink)),
          Text([?vehicle?.name, formats.moment(record.occurredAt)].join(' · '), style: sans(13, color: signal.muted)),
          if (record.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(record.notes, style: sans(15, color: signal.ink)),
            ),
          if (record.completes case final completes?) ..._completion(completes, strings, signal),
          if (note?.tags?.isNotEmpty ?? false) Text(note!.tags!.join(', '), style: sans(14, color: signal.muted)),
          if (note?.relatedId != null) ...[
            const SizedBox(height: Space.sm),
            Text(strings.relatedRecord, style: sans(15, color: signal.ink)),
            if (related == null)
              Text(strings.recordGone, style: sans(14, color: signal.muted))
            else
              TextButton(
                onPressed: () => openRecord(context, related.clientId),
                child: Text(relatedLabel(related, strings, formats)),
              ),
          ],
          if (current == null)
            _Discard(record: record, onDone: close)
          else if (record.syncStatus == SyncStatus.failed || (vehicle != null && vehicle.archivedAt == null))
            _Actions(key: ValueKey('actions-${record.clientId}'), record: record, close: close),
          if (current != null) ...[
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text(
                strings.files,
                style: sans(15, weight: FontWeight.w500, color: signal.ink),
              ),
            ),
            const SizedBox(height: Space.sm),
            AttachedFiles(
              key: ValueKey(record.clientId),
              owner: (garageId: record.garageId, vehicleId: record.vehicleId, recordClientId: record.clientId),
              location: Routes.record(record.clientId),
              canAdd: vehicle != null && vehicle.archivedAt == null,
            ),
          ],
        ];
      },
    );
  }
}

/// What came of the reminders the record completes.
List<Widget> _completion(Completed completes, Strings strings, Signal signal) {
  String? named(CompletionOutcome outcome) {
    final titles = [
      for (final row in completes.reminders)
        if (row.outcome == outcome) row.title,
    ];
    return titles.isEmpty ? null : titles.join(', ');
  }

  return [
    if (named(CompletionOutcome.completed) case final titles?)
      Text(strings.careCompleted(titles), style: sans(15, color: signal.ink)),
    for (final note in [
      if (named(CompletionOutcome.alreadyDone) case final titles?) strings.careTaken(titles),
      if (named(CompletionOutcome.gone) != null) strings.careVanished,
    ])
      Padding(
        padding: const EdgeInsets.only(top: Space.sm),
        child: Notice(note, tone: NoticeTone.information),
      ),
  ];
}

class _Actions extends ConsumerStatefulWidget {
  const _Actions({super.key, required this.record, required this.close});
  final LocalRecord record;
  final VoidCallback close;
  @override
  ConsumerState<_Actions> createState() => _ActionsState();
}

class _ActionsState extends ConsumerState<_Actions> {
  LocalRecord? _confirm;
  bool _busy = false;
  String? _error;

  Future<void> _repeat(String account, String currency) async {
    final row = widget.record;
    final type = RecordType.fromJson(row.recordType);
    final path = switch (type) {
      RecordType.reading => Routes.reading,
      RecordType.maintenance => Routes.maintenance,
      RecordType.note => Routes.note,
      RecordType.fuel => Routes.fuel,
      RecordType.charging => Routes.charging,
      RecordType.expense => Routes.expense,
    };
    final store = ref.read(localStoreProvider(account));
    final id = '${row.vehicleId}:${type.value}';
    final strings = Strings.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final started = await store.startDraft(
        row.garageId,
        id,
        CaptureDraft.repeat(row, ref.read(formatsProvider), currency, ref.read(clockProvider)()),
      );
      if (!started) {
        if (mounted) setState(() => _error = strings.draftExists);
        return;
      }
      if (mounted && ref.read(accountIdProvider) == account) {
        // Replace the source sheet so it cannot cover Undo after the new save.
        final destination = '${path(Routes.history)}?vehicle=${row.vehicleId}';
        final fromHistory = openedInApp(GoRouterState.of(context));
        Router.neglect(context, () {
          if (fromHistory) {
            openForm(context, destination, Routes.history);
          } else {
            context.go(destination);
          }
        });
      }
    } on Object {
      if (mounted) setState(() => _error = strings.draftFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(LocalRecord record) async {
    final account = ref.read(accountIdProvider)!;
    final sync = ref.read(syncProvider(account).notifier);
    final files = ref.read(attachmentStoreProvider(account));
    final api = ref.read(recordApiProvider);
    final s = Strings.of(context);
    final close = widget.close;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (record.syncStatus == SyncStatus.synced) {
        if ((await files.watch(record.garageId).first).any(
          (f) => f.recordClientId == record.clientId && f.syncStatus != SyncStatus.synced,
        )) {
          if (mounted) setState(() => _error = s.recordFilesWaiting);
          return;
        }
        await api.remove(record);
      }
      if (!await files.dropRecord(record)) {
        if (mounted) setState(() => _error = s.recordSending);
        return;
      }
      if (mounted) close();
    } on Object catch (error) {
      if (mounted) {
        setState(
          () =>
              _error = error is ApiFailure && error.code == 'stale_record' ? s.recordChanged : changeProblem(error, s),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _confirm = null;
        });
      }
      unawaited(sync.sync(pull: false));
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final account = ref.watch(accountIdProvider);
    if (account == null) return const SizedBox.shrink();
    final garage = ref.watch(personalGarageProvider(account)).value;
    final role = garage?.role;
    if (role == null || role == GarageRole.viewer) return const SizedBox.shrink();
    final s = Strings.of(context);
    final refused = record.syncStatus == SyncStatus.failed;
    final sending = record.syncStatus == SyncStatus.pending && record.attempts > 0;
    final vehicle = ref.watch(vehiclesProvider).where((v) => v.id == record.vehicleId).firstOrNull;
    final canRepeat =
        vehicle != null &&
        (record.fuelJson == null || vehicle.powertrain.takesFuel) &&
        (record.chargingJson == null || vehicle.powertrain.plugsIn);
    final draft = ref.watch(correctionsProvider).value?[record.clientId];
    void open(bool review) {
      final uri = Uri(
        path: '${Routes.history}/edit',
        queryParameters: {'record': record.clientId, if (review) 'review': '${record.version}'},
      );
      openForm(context, '$uri', Routes.record(record.clientId));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.sm,
      children: [
        const SizedBox(height: Space.sm),
        if (_error case final problem?) Notice(problem, tone: NoticeTone.problem),
        if (_confirm == null && canRepeat)
          ActionButton(
            label: s.repeatRecord,
            style: ActionStyle.outlined,
            onPressed: _busy ? null : () => _repeat(account, garage!.currency),
          ),
        if (_confirm == null && record.noteJson != null && vehicle != null)
          ActionButton(
            label: s.careFromNote,
            style: ActionStyle.outlined,
            onPressed: _busy
                ? null
                : () => openForm(
                    context,
                    Routes.newReminder(Routes.history, note: record.clientId),
                    Routes.record(record.clientId),
                  ),
          ),
        if (_confirm == null && (record.visit ?? record.expense) != null && vehicle != null && !refused)
          ActionButton(
            label: s.careFromRecord,
            style: ActionStyle.outlined,
            onPressed: _busy
                ? null
                : () => openForm(
                    context,
                    Routes.newReminder(Routes.history, visit: record.clientId),
                    Routes.record(record.clientId),
                  ),
          ),
        if (refused) ...[
          Notice(s.syncRefusedHelp, tone: NoticeTone.problem),
          ActionButton(
            label: s.openNeedsAttention,
            onPressed: () {
              Router.neglect(context, () => openForm(context, Routes.attention, Routes.history));
            },
          ),
        ] else if (sending)
          Notice(s.recordSending, tone: NoticeTone.information)
        else if (_confirm case final original?) ...[
          Notice(
            [
              s.removeRecordAsk,
              if (original.completes?.reminders.any((row) => row.outcome == CompletionOutcome.completed) ?? false)
                s.careReopens,
            ].join(' '),
            tone: NoticeTone.warning,
          ),
          ActionButton(
            label: s.deletePermanently,
            style: ActionStyle.danger,
            onPressed: _busy ? null : () => _delete(original),
          ),
          ActionButton(
            label: s.cancel,
            style: ActionStyle.outlined,
            onPressed: _busy ? null : () => setState(() => _confirm = null),
          ),
        ] else if (draft != null) ...[
          ActionButton(label: s.reviewEdit, onPressed: () => open(true)),
          _Discard(record: record),
        ] else ...[
          ActionButton(label: s.editRecord, style: ActionStyle.outlined, onPressed: () => open(false)),
          ActionButton(
            label: s.removeRecord,
            style: ActionStyle.dangerOutlined,
            onPressed: () => setState(() => _confirm = record),
          ),
        ],
      ],
    );
  }
}

class _Discard extends ConsumerStatefulWidget {
  const _Discard({required this.record, this.onDone});
  final LocalRecord record;
  final VoidCallback? onDone;
  @override
  ConsumerState<_Discard> createState() => _DiscardState();
}

class _DiscardState extends ConsumerState<_Discard> {
  bool failed = false;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Column(
      children: [
        if (failed) Notice(s.notSavedHere, tone: NoticeTone.problem),
        ActionButton(
          label: s.forgetEdit,
          style: ActionStyle.outlined,
          onPressed: () async {
            final account = ref.read(accountIdProvider)!;
            try {
              await ref.read(localStoreProvider(account)).forgetCorrection(widget.record);
              if (mounted) widget.onDone?.call();
            } on Object {
              if (mounted) setState(() => failed = true);
            }
          },
        ),
      ],
    );
  }
}
