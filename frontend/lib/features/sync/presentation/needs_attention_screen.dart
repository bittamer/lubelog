import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/form_frame.dart';
import '../../../app/platform/page.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/sync/record_api.dart';
import '../../../core/sync/sync_engine.dart';
import '../../attachments/domain/attachments.dart';
import '../../attachments/presentation/file_row.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../capture/domain/charging.dart';
import '../../capture/domain/expense.dart';
import '../../capture/domain/maintenance.dart';
import '../../garage/data/garage_repository.dart';
import '../../history/domain/corrections.dart';
import '../../history/domain/timeline.dart';
import '../../history/presentation/fuel_summary.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/conflicts.dart';
import '../domain/sync_controller.dart';

/// Resolve rejected submissions, stale edits and independently entered likely duplicates.
class NeedsAttentionScreen extends ConsumerStatefulWidget {
  const NeedsAttentionScreen({super.key, required this.state});
  final GoRouterState state;

  @override
  ConsumerState<NeedsAttentionScreen> createState() => _NeedsAttentionScreenState();
}

class _NeedsAttentionScreenState extends ConsumerState<NeedsAttentionScreen> {
  String? _banner;
  NoticeTone _bannerTone = NoticeTone.information;
  bool _showSettingsLink = false;
  bool _busy = false;

  /// Keys for inline expanded flows so only one confirmation or picker is open at a time.
  String? _reassigning;
  String? _discarding;

  @override
  void initState() {
    super.initState();
    // Opened directly by URL, no shell underneath has triggered a sync pass yet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || openedFrom(widget.state) != null) return;
      if (ref.read(accountIdProvider) case final account?) unawaited(ref.read(syncProvider(account).notifier).sync());
    });
  }

  void _notify(String message, {NoticeTone tone = NoticeTone.information, bool settings = false}) {
    if (!mounted) return;
    setState(() {
      _banner = message;
      _bannerTone = tone;
      _showSettingsLink = settings;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _banner = null;
      _showSettingsLink = false;
    });
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retryRecord(String account, LocalRecord record) => _run(() async {
    final s = Strings.of(context);
    try {
      final ok = await ref.read(localStoreProvider(account)).retryRefused(record);
      if (!ok) {
        _notify(s.recordChanged, tone: NoticeTone.warning);
        return;
      }
      unawaited(ref.read(syncProvider(account).notifier).sync(pull: false));
    } on Object {
      _notify(s.syncStorage, tone: NoticeTone.problem);
    }
  });

  Future<void> _reassignRecord(String account, LocalRecord record, Vehicle vehicle) => _run(() async {
    final s = Strings.of(context);
    try {
      final nextId = await ref.read(attachmentStoreProvider(account)).reassignRefusedRecord(record, vehicle.id);
      if (nextId == null) {
        _notify(s.recordChanged, tone: NoticeTone.warning);
        return;
      }
      if (mounted) setState(() => _reassigning = null);
      _notify(s.reassignedNotice(vehicle.name));
      unawaited(ref.read(syncProvider(account).notifier).sync(pull: false));
    } on Object {
      _notify(s.syncStorage, tone: NoticeTone.problem);
    }
  });

  Future<void> _discardRecord(String account, LocalRecord record) => _run(() async {
    final s = Strings.of(context);
    try {
      final ok = await ref.read(attachmentStoreProvider(account)).discardRefusedRecord(record);
      if (!ok) {
        _notify(s.recordChanged, tone: NoticeTone.warning);
        return;
      }
      if (mounted) setState(() => _discarding = null);
    } on Object {
      _notify(s.syncStorage, tone: NoticeTone.problem);
    }
  });

  Future<void> _exportRecord(String account, LocalRecord record, List<LocalAttachment> files) => _run(() async {
    final s = Strings.of(context);
    try {
      final bytes = await ref.read(attachmentStoreProvider(account)).exportWork(PendingWork([record], files, const []));
      if (!mounted) return;
      saveCopy('odometrix-pending.json', bytes, 'application/json');
      _notify(s.exportCheck);
    } on Object {
      _notify(s.exportFailed, tone: NoticeTone.problem);
    }
  });

  Future<void> _retryFile(String account, LocalAttachment file) => _run(() async {
    final s = Strings.of(context);
    try {
      final ok = await ref.read(attachmentStoreProvider(account)).retryRefusedFile(file);
      if (!ok) {
        _notify(s.recordChanged, tone: NoticeTone.warning);
        return;
      }
      unawaited(ref.read(syncProvider(account).notifier).sync(pull: false));
    } on Object {
      _notify(s.syncStorage, tone: NoticeTone.problem);
    }
  });

  Future<void> _reassignFile(String account, LocalAttachment file, Vehicle vehicle) => _run(() async {
    final s = Strings.of(context);
    try {
      final ok = await ref.read(attachmentStoreProvider(account)).reassignRefusedFile(file, vehicle.id);
      if (!ok) {
        _notify(s.recordChanged, tone: NoticeTone.warning);
        return;
      }
      if (mounted) setState(() => _reassigning = null);
      _notify(s.reassignedNotice(vehicle.name));
      unawaited(ref.read(syncProvider(account).notifier).sync(pull: false));
    } on Object {
      _notify(s.syncStorage, tone: NoticeTone.problem);
    }
  });

  Future<void> _discardFile(String account, LocalAttachment file) => _run(() async {
    final s = Strings.of(context);
    try {
      final ok = await ref.read(attachmentStoreProvider(account)).discardRefusedFile(file);
      if (!ok) {
        _notify(s.recordChanged, tone: NoticeTone.warning);
        return;
      }
      if (mounted) setState(() => _discarding = null);
    } on Object {
      _notify(s.syncStorage, tone: NoticeTone.problem);
    }
  });

  Future<void> _exportFile(String account, LocalAttachment file) => _run(() async {
    final s = Strings.of(context);
    try {
      final bytes = await ref
          .read(attachmentStoreProvider(account))
          .exportWork(PendingWork(const [], [file], const []));
      if (!mounted) return;
      saveCopy('odometrix-pending.json', bytes, 'application/json');
      _notify(s.exportCheck);
    } on Object {
      _notify(s.exportFailed, tone: NoticeTone.problem);
    }
  });

  Future<void> _exportEdit(String account, LocalRecord proposal) => _run(() async {
    final s = Strings.of(context);
    try {
      final meta = LocalMetaData(
        name: 'correction:${proposal.garageId}:${proposal.clientId}',
        value: jsonEncode(proposal.toJson()),
      );
      final bytes = await ref
          .read(attachmentStoreProvider(account))
          .exportWork(PendingWork(const [], const [], [meta]));
      if (!mounted) return;
      saveCopy('odometrix-pending.json', bytes, 'application/json');
      _notify(s.exportCheck);
    } on Object {
      _notify(s.exportFailed, tone: NoticeTone.problem);
    }
  });

  Future<void> _discardEdit(String account, LocalRecord proposal) => _run(() async {
    final s = Strings.of(context);
    try {
      await ref.read(localStoreProvider(account)).forgetCorrection(proposal);
      if (mounted) setState(() => _discarding = null);
    } on Object {
      _notify(s.syncStorage, tone: NoticeTone.problem);
    }
  });

  Future<void> _signInAgain() => _run(() async {
    final s = Strings.of(context);
    try {
      await ref.read(authControllerProvider.notifier).check();
      // If the server ended the session, AuthController routes to /sign-in while preserving
      // pending work. If the session is still active, explain how to switch accounts safely.
      if (mounted && ref.read(accountIdProvider) != null) {
        _notify(s.signInPermissionHelp, tone: NoticeTone.warning, settings: true);
      }
    } on ApiFailure {
      _notify(s.cantConnect, tone: NoticeTone.problem);
    }
  });

  Future<void> _keepBoth(String account, LikelyDuplicate pair) => _run(() async {
    final s = Strings.of(context);
    try {
      await ref
          .read(localStoreProvider(account))
          .keepBoth(pair.first.garageId, pair.first.clientId, pair.second.clientId);
      if (mounted) setState(() => _discarding = null);
    } on Object {
      _notify(s.syncStorage, tone: NoticeTone.problem);
    }
  });

  Future<void> _removeDuplicateEntry(String account, LocalRecord record) => _run(() async {
    final s = Strings.of(context);
    final files = ref.read(attachmentStoreProvider(account));
    final api = ref.read(recordApiProvider);
    final sync = ref.read(syncProvider(account).notifier);
    try {
      if (record.syncStatus == SyncStatus.failed) {
        if (!await files.discardRefusedRecord(record)) {
          _notify(s.recordChanged, tone: NoticeTone.warning);
          return;
        }
      } else if (record.syncStatus == SyncStatus.synced) {
        if ((await files.watch(record.garageId).first).any(
          (f) => f.recordClientId == record.clientId && f.syncStatus != SyncStatus.synced,
        )) {
          _notify(s.recordFilesWaiting, tone: NoticeTone.problem);
          return;
        }
        await api.remove(record);
        if (!await files.dropRecord(record)) {
          _notify(s.recordChanged, tone: NoticeTone.warning);
          return;
        }
      } else {
        if (!await files.dropRecord(record)) {
          _notify(s.recordSending, tone: NoticeTone.problem);
          return;
        }
      }
      if (mounted) setState(() => _discarding = null);
      unawaited(sync.sync(pull: false));
    } on Object catch (error) {
      _notify(
        error is ApiFailure && error.code == 'stale_record' ? s.recordChanged : changeProblem(error, s),
        tone: NoticeTone.problem,
      );
    }
  });

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountIdProvider);
    if (account == null) return ColoredBox(color: Signal.of(context).surface);
    // Keep sync alive while the owner resolves items here.
    ref.watch(syncProvider(account).select((_) => null));
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final attention = ref.watch(attentionProvider);
    final garage = ref.watch(personalGarageProvider(account)).value;
    final allVehicles = ref.watch(vehicleListProvider).value ?? const <Vehicle>[];
    final activeVehicles = ref.watch(vehiclesProvider);
    final vehiclesById = {for (final v in allVehicles) v.id: v};
    final attachments = ref.watch(attachmentsProvider).value ?? const <LocalAttachment>[];

    List<LocalAttachment> filesOf(LocalRecord record) => [
      for (final file in attachments)
        if (file.recordClientId == record.clientId) file,
    ];

    return FormFrame(
      title: strings.needsAttention,
      onClose: () => closeForm(context, widget.state, Routes.home),
      children: [
        if (_banner case final banner?) ...[
          Notice(banner, tone: _bannerTone),
          if (_showSettingsLink) ...[
            const SizedBox(height: Space.sm),
            ActionButton(
              label: strings.settings,
              style: ActionStyle.outlined,
              onPressed: () => context.go(Routes.settings),
            ),
          ],
          const SizedBox(height: Space.md),
        ],
        if (attention.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Space.lg),
            child: EmptyNote(
              icon: SignalIcons.check,
              heading: strings.needsAttentionEmptyTitle,
              text: strings.needsAttentionEmpty,
            ),
          )
        else ...[
          if (attention.refusedCount > 0) ...[
            _SectionHeading(strings.notAcceptedSection(attention.refusedCount)),
            for (final record in attention.refusedRecords)
              _RefusedRecordCard(
                key: ValueKey('refused-record-${record.clientId}'),
                record: record,
                vehicle: vehiclesById[record.vehicleId],
                activeVehicles: activeVehicles,
                allVehicles: allVehicles,
                role: garage?.role,
                files: filesOf(record),
                formats: formats,
                busy: _busy,
                reassigning: _reassigning == 'record:${record.clientId}',
                discarding: _discarding == 'record:${record.clientId}',
                onCorrect: () =>
                    openForm(context, '${Routes.attention}/edit?record=${record.clientId}', Routes.attention),
                onToggleReassign: () => setState(() {
                  final key = 'record:${record.clientId}';
                  _reassigning = _reassigning == key ? null : key;
                  _discarding = null;
                }),
                onReassign: (vehicle) => _reassignRecord(account, record, vehicle),
                onOpenVehicle: () => context.go(Routes.vehicle(record.vehicleId)),
                onSignIn: _signInAgain,
                onRetry: () => _retryRecord(account, record),
                onExport: () => _exportRecord(account, record, filesOf(record)),
                onOpenFile: (fileId) => openFile(context, fileId, Routes.attention),
                onToggleDiscard: () => setState(() {
                  final key = 'record:${record.clientId}';
                  _discarding = _discarding == key ? null : key;
                  _reassigning = null;
                }),
                onConfirmDiscard: () => _discardRecord(account, record),
              ),
            for (final record in attention.unreadable)
              _UnreadableCard(
                key: ValueKey('unreadable-${record.clientId}'),
                record: record,
                vehicle: vehiclesById[record.vehicleId],
                files: filesOf(record),
                formats: formats,
                busy: _busy,
                discarding: _discarding == 'record:${record.clientId}',
                onExport: () => _exportRecord(account, record, filesOf(record)),
                onToggleDiscard: () => setState(() {
                  final key = 'record:${record.clientId}';
                  _discarding = _discarding == key ? null : key;
                  _reassigning = null;
                }),
                onConfirmDiscard: () => _discardRecord(account, record),
              ),
            for (final file in attention.refusedFiles)
              _RefusedFileCard(
                key: ValueKey('refused-file-${file.clientId}'),
                file: file,
                vehicle: vehiclesById[file.vehicleId],
                activeVehicles: activeVehicles,
                role: garage?.role,
                formats: formats,
                busy: _busy,
                reassigning: _reassigning == 'file:${file.clientId}',
                discarding: _discarding == 'file:${file.clientId}',
                onOpenFile: () => openFile(context, file.clientId, Routes.attention),
                onToggleReassign: () => setState(() {
                  final key = 'file:${file.clientId}';
                  _reassigning = _reassigning == key ? null : key;
                  _discarding = null;
                }),
                onReassign: (vehicle) => _reassignFile(account, file, vehicle),
                onOpenVehicle: () => context.go(Routes.vehicle(file.vehicleId)),
                onSignIn: _signInAgain,
                onRetry: () => _retryFile(account, file),
                onExport: () => _exportFile(account, file),
                onToggleDiscard: () => setState(() {
                  final key = 'file:${file.clientId}';
                  _discarding = _discarding == key ? null : key;
                  _reassigning = null;
                }),
                onConfirmDiscard: () => _discardFile(account, file),
              ),
          ],
          if (attention.staleEdits.isNotEmpty) ...[
            _SectionHeading(strings.staleEditsSection(attention.staleEdits.length)),
            for (final stale in attention.staleEdits)
              _StaleEditCard(
                key: ValueKey('stale-edit-${stale.proposal.clientId}'),
                stale: stale,
                vehicle: vehiclesById[stale.proposal.vehicleId],
                formats: formats,
                busy: _busy,
                discarding: _discarding == 'edit:${stale.proposal.clientId}',
                onReview: stale.current == null || !stale.proposal.readable
                    ? null
                    : () => openForm(
                        context,
                        '${Routes.attention}/edit?record=${stale.current!.clientId}&review=${stale.current!.version}',
                        Routes.attention,
                      ),
                onExport: () => _exportEdit(account, stale.proposal),
                onToggleDiscard: () => setState(() {
                  final key = 'edit:${stale.proposal.clientId}';
                  _discarding = _discarding == key ? null : key;
                  _reassigning = null;
                }),
                onConfirmDiscard: () => _discardEdit(account, stale.proposal),
              ),
          ],
          if (attention.duplicates.isNotEmpty) ...[
            _SectionHeading(strings.likelyDuplicatesSection(attention.duplicates.length)),
            for (final pair in attention.duplicates)
              _DuplicateCard(
                key: ValueKey('duplicate-${pair.key}'),
                pair: pair,
                vehicle: vehiclesById[pair.first.vehicleId],
                firstFiles: filesOf(pair.first),
                secondFiles: filesOf(pair.second),
                formats: formats,
                canDelete: garage?.role != null && garage!.role != GarageRole.viewer,
                busy: _busy,
                confirmingId: _discarding?.startsWith('dup:${pair.key}:') == true
                    ? _discarding!.substring('dup:${pair.key}:'.length)
                    : null,
                onKeepBoth: () => _keepBoth(account, pair),
                onOpenEntry: (clientId) => openRecord(context, clientId),
                onAskRemove: (clientId) => setState(() {
                  final key = 'dup:${pair.key}:$clientId';
                  _discarding = _discarding == key ? null : key;
                  _reassigning = null;
                }),
                onConfirmRemove: (record) => _removeDuplicateEntry(account, record),
              ),
          ],
        ],
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.sm, bottom: Space.sm),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: sans(14, weight: FontWeight.w600, color: Signal.of(context).muted),
      ),
    ),
  );
}

class _CardFrame extends StatelessWidget {
  const _CardFrame({required this.problem, required this.children});
  final bool problem;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: signal.panel,
          borderRadius: Radii.panel,
          border: Border.all(color: problem ? signal.bad : signal.line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: children),
        ),
      ),
    );
  }
}

class _FactsBox extends StatelessWidget {
  const _FactsBox(this.rows);
  final List<(String label, String value)> rows;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: signal.well,
        borderRadius: Radii.control,
        border: Border.all(color: signal.line),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, (label, value)) in rows.indexed)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: index == 0 ? null : Border(top: BorderSide(color: signal.line)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(label, style: sans(13, color: signal.muted)),
                      Text(
                        value,
                        style: sans(14, weight: FontWeight.w600, color: signal.ink),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RefusedRecordCard extends StatelessWidget {
  const _RefusedRecordCard({
    super.key,
    required this.record,
    required this.vehicle,
    required this.activeVehicles,
    required this.allVehicles,
    required this.role,
    required this.files,
    required this.formats,
    required this.busy,
    required this.reassigning,
    required this.discarding,
    required this.onCorrect,
    required this.onToggleReassign,
    required this.onReassign,
    required this.onOpenVehicle,
    required this.onSignIn,
    required this.onRetry,
    required this.onExport,
    required this.onOpenFile,
    required this.onToggleDiscard,
    required this.onConfirmDiscard,
  });

  final LocalRecord record;
  final Vehicle? vehicle;
  final List<Vehicle> activeVehicles, allVehicles;
  final GarageRole? role;
  final List<LocalAttachment> files;
  final Formats formats;
  final bool busy, reassigning, discarding;
  final VoidCallback onCorrect,
      onToggleReassign,
      onOpenVehicle,
      onSignIn,
      onRetry,
      onExport,
      onToggleDiscard,
      onConfirmDiscard;
  final ValueChanged<Vehicle> onReassign;
  final ValueChanged<String> onOpenFile;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final compatible = compatibleActiveVehicles(record, activeVehicles, role);
    final canReassign = recordCanReassign(record, compatible);
    final canCorrect = recordCanCorrect(record, role, activeVehicles, allVehicles);
    final needsLogin = refusalNeedsLogin(record.lastError);
    final canRetry = record.lastError != 'conflict';
    final canOpenVehicle = record.lastError == 'vehicle_archived' && vehicle != null;
    final affected = affectedFieldsForRecord(record).map((f) => _fieldLabel(f, strings)).join(', ');
    final effects = provisionalEffectsForRecord(
      record,
      waitingFiles: files.length,
    ).map((e) => _effectLabel(e, strings, files.length)).join(' · ');
    final primaryReassign = canReassign && !needsLogin;
    final primaryCorrect = !primaryReassign && !needsLogin && canCorrect;

    return _CardFrame(
      problem: true,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.start,
          spacing: Space.sm,
          runSpacing: Space.xs,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_recordHeadline(record, strings, formats), style: reading(22, height: 1.15, color: signal.ink)),
                Text(
                  [vehicle?.name ?? strings.unknownVehicle, formats.moment(record.occurredAt)].join(' · '),
                  style: sans(13, color: signal.muted),
                ),
              ],
            ),
            StatusTag(strings.notAccepted, icon: SignalIcons.alert, problem: true),
          ],
        ),
        Text(
          _recordRefusalReason(record, strings),
          style: sans(14, weight: FontWeight.w500, color: signal.bad),
        ),
        _FactsBox([
          (strings.affectedFields, affected),
          (strings.provisionalEffects, effects),
          if (files.isNotEmpty) (strings.attachedFiles, files.map((f) => f.name).join(', ')),
        ]),
        if (files.isNotEmpty)
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: [
              for (final file in files)
                TextButton(
                  onPressed: () => onOpenFile(file.clientId),
                  child: Text(
                    strings.openFile(file.name),
                    style: sans(14, weight: FontWeight.w600, color: signal.action),
                  ),
                ),
            ],
          ),
        if (reassigning) ...[
          Text(
            strings.chooseNewVehicle,
            style: sans(14, weight: FontWeight.w600, color: signal.ink),
          ),
          for (final target in compatible)
            ActionButton(
              label: target.name,
              style: ActionStyle.outlined,
              onPressed: busy ? null : () => onReassign(target),
            ),
          ActionButton(label: strings.cancel, style: ActionStyle.outlined, onPressed: busy ? null : onToggleReassign),
        ] else if (discarding) ...[
          Notice(
            files.isEmpty ? strings.discardEntryAsk : strings.discardEntryFilesAsk(files.length),
            tone: NoticeTone.warning,
          ),
          ActionButton(
            label: strings.confirmDiscard,
            style: ActionStyle.danger,
            onPressed: busy ? null : onConfirmDiscard,
          ),
          ActionButton(label: strings.cancel, style: ActionStyle.outlined, onPressed: busy ? null : onToggleDiscard),
        ] else ...[
          if (needsLogin)
            ActionButton(label: strings.signInAgain, style: ActionStyle.filled, onPressed: busy ? null : onSignIn),
          if (canReassign)
            ActionButton(
              label: strings.moveToVehicle,
              style: primaryReassign ? ActionStyle.filled : ActionStyle.outlined,
              onPressed: busy ? null : onToggleReassign,
            ),
          if (canCorrect)
            ActionButton(
              label: strings.correctEntry,
              style: primaryCorrect ? ActionStyle.filled : ActionStyle.outlined,
              onPressed: busy ? null : onCorrect,
            ),
          if (canOpenVehicle)
            ActionButton(
              label: strings.openVehicle,
              style: ActionStyle.outlined,
              onPressed: busy ? null : onOpenVehicle,
            ),
          if (canRetry)
            ActionButton(label: strings.retryEntry, style: ActionStyle.outlined, onPressed: busy ? null : onRetry),
          ActionPair(
            ActionButton(label: strings.exportEntry, style: ActionStyle.outlined, onPressed: busy ? null : onExport),
            ActionButton(
              label: strings.discardEntry,
              style: ActionStyle.dangerOutlined,
              onPressed: busy ? null : onToggleDiscard,
            ),
          ),
        ],
      ],
    );
  }
}

/// An unsent entry of another version of the app. Nothing here may look inside it.
class _UnreadableCard extends StatelessWidget {
  const _UnreadableCard({
    super.key,
    required this.record,
    required this.vehicle,
    required this.files,
    required this.formats,
    required this.busy,
    required this.discarding,
    required this.onExport,
    required this.onToggleDiscard,
    required this.onConfirmDiscard,
  });

  final LocalRecord record;
  final Vehicle? vehicle;
  final List<LocalAttachment> files;
  final Formats formats;
  final bool busy, discarding;
  final VoidCallback onExport, onToggleDiscard, onConfirmDiscard;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    return _CardFrame(
      problem: true,
      children: [
        Text(strings.unreadableEntry, style: reading(22, height: 1.15, color: signal.ink)),
        Text(
          [vehicle?.name ?? strings.unknownVehicle, formats.moment(record.occurredAt)].join(' · '),
          style: sans(13, color: signal.muted),
        ),
        Text(strings.unreadableHelp, style: sans(14, color: signal.ink)),
        if (files.isNotEmpty) _FactsBox([(strings.attachedFiles, files.map((file) => file.name).join(', '))]),
        if (discarding) ...[
          Notice(
            files.isEmpty ? strings.discardEntryAsk : strings.discardEntryFilesAsk(files.length),
            tone: NoticeTone.warning,
          ),
          ActionButton(
            label: strings.confirmDiscard,
            style: ActionStyle.danger,
            onPressed: busy ? null : onConfirmDiscard,
          ),
          ActionButton(label: strings.cancel, style: ActionStyle.outlined, onPressed: busy ? null : onToggleDiscard),
        ] else ...[
          ActionButton(label: strings.exportEntry, style: ActionStyle.filled, onPressed: busy ? null : onExport),
          ActionButton(
            label: strings.discardEntry,
            style: ActionStyle.dangerOutlined,
            onPressed: busy ? null : onToggleDiscard,
          ),
        ],
      ],
    );
  }
}

class _RefusedFileCard extends StatelessWidget {
  const _RefusedFileCard({
    super.key,
    required this.file,
    required this.vehicle,
    required this.activeVehicles,
    required this.role,
    required this.formats,
    required this.busy,
    required this.reassigning,
    required this.discarding,
    required this.onOpenFile,
    required this.onToggleReassign,
    required this.onReassign,
    required this.onOpenVehicle,
    required this.onSignIn,
    required this.onRetry,
    required this.onExport,
    required this.onToggleDiscard,
    required this.onConfirmDiscard,
  });

  final LocalAttachment file;
  final Vehicle? vehicle;
  final List<Vehicle> activeVehicles;
  final GarageRole? role;
  final Formats formats;
  final bool busy, reassigning, discarding;
  final VoidCallback onOpenFile,
      onToggleReassign,
      onOpenVehicle,
      onSignIn,
      onRetry,
      onExport,
      onToggleDiscard,
      onConfirmDiscard;
  final ValueChanged<Vehicle> onReassign;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final missing = file.lastError == SyncEngine.fileMissing;
    final targets = reassignableVehiclesForFile(file, activeVehicles, role);
    final canReassign =
        targets.isNotEmpty && (file.lastError == 'vehicle_archived' || file.lastError == ApiFailure.notFound);
    final needsLogin = refusalNeedsLogin(file.lastError);
    final canRetry = !missing && file.lastError != 'unsupported_file';
    final canOpenVehicle = file.lastError == 'vehicle_archived' && vehicle != null;
    final affected = affectedFieldsForFile(file).map((f) => _fieldLabel(f, strings)).join(', ');

    return _CardFrame(
      problem: true,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.start,
          spacing: Space.sm,
          runSpacing: Space.xs,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.name,
                  style: sans(17, weight: FontWeight.w600, color: signal.ink),
                ),
                Text(
                  [vehicle?.name ?? strings.unknownVehicle, formats.fileSize(file.size)].join(' · '),
                  style: sans(13, color: signal.muted),
                ),
              ],
            ),
            StatusTag(strings.notAccepted, icon: SignalIcons.alert, problem: true),
          ],
        ),
        Text(
          _fileRefusalReason(file, strings),
          style: sans(14, weight: FontWeight.w500, color: signal.bad),
        ),
        _FactsBox([(strings.affectedFields, affected), (strings.provisionalEffects, strings.effectLocalFileOnly)]),
        if (reassigning) ...[
          Text(
            strings.chooseNewVehicle,
            style: sans(14, weight: FontWeight.w600, color: signal.ink),
          ),
          for (final target in targets)
            ActionButton(
              label: target.name,
              style: ActionStyle.outlined,
              onPressed: busy ? null : () => onReassign(target),
            ),
          ActionButton(label: strings.cancel, style: ActionStyle.outlined, onPressed: busy ? null : onToggleReassign),
        ] else if (discarding) ...[
          Notice(strings.discardFileAsk(file.name), tone: NoticeTone.warning),
          ActionButton(
            label: strings.confirmDiscard,
            style: ActionStyle.danger,
            onPressed: busy ? null : onConfirmDiscard,
          ),
          ActionButton(label: strings.cancel, style: ActionStyle.outlined, onPressed: busy ? null : onToggleDiscard),
        ] else ...[
          if (needsLogin)
            ActionButton(label: strings.signInAgain, style: ActionStyle.filled, onPressed: busy ? null : onSignIn),
          if (canReassign)
            ActionButton(
              label: strings.moveToVehicle,
              style: needsLogin ? ActionStyle.outlined : ActionStyle.filled,
              onPressed: busy ? null : onToggleReassign,
            ),
          if (canOpenVehicle)
            ActionButton(
              label: strings.openVehicle,
              style: ActionStyle.outlined,
              onPressed: busy ? null : onOpenVehicle,
            ),
          if (!missing)
            ActionButton(
              label: strings.openFileLabel,
              style: ActionStyle.outlined,
              onPressed: busy ? null : onOpenFile,
            ),
          if (canRetry)
            ActionButton(label: strings.retryEntry, style: ActionStyle.outlined, onPressed: busy ? null : onRetry),
          if (missing)
            ActionButton(
              label: strings.discardEntry,
              style: ActionStyle.dangerOutlined,
              onPressed: busy ? null : onToggleDiscard,
            )
          else
            ActionPair(
              ActionButton(label: strings.exportEntry, style: ActionStyle.outlined, onPressed: busy ? null : onExport),
              ActionButton(
                label: strings.discardEntry,
                style: ActionStyle.dangerOutlined,
                onPressed: busy ? null : onToggleDiscard,
              ),
            ),
        ],
      ],
    );
  }
}

class _StaleEditCard extends StatelessWidget {
  const _StaleEditCard({
    super.key,
    required this.stale,
    required this.vehicle,
    required this.formats,
    required this.busy,
    required this.discarding,
    required this.onReview,
    required this.onExport,
    required this.onToggleDiscard,
    required this.onConfirmDiscard,
  });

  final StaleEdit stale;
  final Vehicle? vehicle;
  final Formats formats;
  final bool busy, discarding;
  final VoidCallback? onReview;
  final VoidCallback onExport, onToggleDiscard, onConfirmDiscard;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final proposal = stale.proposal;
    return _CardFrame(
      problem: false,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.start,
          spacing: Space.sm,
          runSpacing: Space.xs,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_recordHeadline(proposal, strings, formats), style: reading(22, height: 1.15, color: signal.ink)),
                Text(
                  [vehicle?.name ?? strings.unknownVehicle, formats.moment(proposal.occurredAt)].join(' · '),
                  style: sans(13, color: signal.muted),
                ),
              ],
            ),
            StatusTag(strings.reviewEdit, icon: SignalIcons.edit, warning: true),
          ],
        ),
        Text(
          stale.current == null ? strings.staleEditGone : strings.staleEditChanged,
          style: sans(14, color: signal.muted),
        ),
        _FactsBox([
          (strings.affectedFields, strings.fieldRecordDetails),
          (strings.provisionalEffects, strings.effectSeparateEdit),
        ]),
        if (discarding) ...[
          Notice(strings.discardEntryAsk, tone: NoticeTone.warning),
          ActionButton(
            label: strings.confirmDiscard,
            style: ActionStyle.danger,
            onPressed: busy ? null : onConfirmDiscard,
          ),
          ActionButton(label: strings.cancel, style: ActionStyle.outlined, onPressed: busy ? null : onToggleDiscard),
        ] else ...[
          if (onReview case final review?)
            ActionButton(label: strings.reviewEdit, style: ActionStyle.filled, onPressed: busy ? null : review),
          ActionPair(
            ActionButton(label: strings.exportEntry, style: ActionStyle.outlined, onPressed: busy ? null : onExport),
            ActionButton(
              label: strings.forgetEdit,
              style: ActionStyle.dangerOutlined,
              onPressed: busy ? null : onToggleDiscard,
            ),
          ),
        ],
      ],
    );
  }
}

class _DuplicateCard extends StatelessWidget {
  const _DuplicateCard({
    super.key,
    required this.pair,
    required this.vehicle,
    required this.firstFiles,
    required this.secondFiles,
    required this.formats,
    required this.canDelete,
    required this.busy,
    required this.confirmingId,
    required this.onKeepBoth,
    required this.onOpenEntry,
    required this.onAskRemove,
    required this.onConfirmRemove,
  });

  final LikelyDuplicate pair;
  final Vehicle? vehicle;
  final List<LocalAttachment> firstFiles, secondFiles;
  final Formats formats;
  final bool canDelete, busy;
  final String? confirmingId;
  final VoidCallback onKeepBoth;
  final ValueChanged<String> onOpenEntry, onAskRemove;
  final ValueChanged<LocalRecord> onConfirmRemove;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final typeLabel = _recordTypeLabel(pair.first, strings);
    final vehicleName = vehicle?.name ?? strings.unknownVehicle;
    final gapLabel = _gapLabel(pair.timeGap, strings);
    final matchBits = [
      vehicleName,
      typeLabel,
      if (pair.sameCost) strings.compareCost,
      if (pair.sameReading) strings.compareReading,
      gapLabel,
    ].join(' · ');

    Widget entryBox(LocalRecord record, List<LocalAttachment> files) {
      final confirming = confirmingId == record.clientId;
      final statusTag = switch (record.syncStatus) {
        SyncStatus.synced => StatusTag(strings.synced, icon: SignalIcons.check),
        SyncStatus.pending => StatusTag(strings.pending, icon: SignalIcons.clock),
        SyncStatus.failed => StatusTag(strings.notAccepted, icon: SignalIcons.alert, problem: true),
      };
      final cost = _recordCost(record, strings, formats);
      final readingValue = record.odometer(formats);
      final fileSummary = files.isEmpty
          ? strings.noFiles
          : '${strings.fileCount(files.length)} (${files.map((f) => f.name).join(', ')})';

      return DecoratedBox(
        decoration: BoxDecoration(
          color: signal.well,
          borderRadius: Radii.control,
          border: Border.all(color: confirming ? signal.bad : signal.line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Align(alignment: Alignment.centerLeft, child: statusTag),
              Text(_recordHeadline(record, strings, formats), style: reading(19, height: 1.15, color: signal.ink)),
              _compareLine(signal, strings.compareVehicle, vehicleName),
              _compareLine(signal, strings.compareType, typeLabel),
              _compareLine(signal, strings.compareTime, formats.moment(record.occurredAt)),
              _compareLine(signal, strings.compareCost, cost ?? strings.notSet),
              _compareLine(
                signal,
                strings.compareReading,
                readingValue == null ? strings.notSet : formats.odometerText(readingValue),
              ),
              _compareLine(signal, strings.compareFiles, fileSummary),
              const SizedBox(height: 2),
              ActionButton(
                label: strings.openEntry,
                style: ActionStyle.outlined,
                onPressed: busy ? null : () => onOpenEntry(record.clientId),
              ),
              if (canDelete) ...[
                if (confirming) ...[
                  Notice(
                    files.isEmpty ? strings.removeDuplicateAsk : strings.removeDuplicateFilesAsk(files.length),
                    tone: NoticeTone.warning,
                  ),
                  ActionButton(
                    label: strings.deletePermanently,
                    style: ActionStyle.danger,
                    onPressed: busy ? null : () => onConfirmRemove(record),
                  ),
                  ActionButton(
                    label: strings.cancel,
                    style: ActionStyle.outlined,
                    onPressed: busy ? null : () => onAskRemove(record.clientId),
                  ),
                ] else
                  ActionButton(
                    label: strings.removeThisEntry,
                    style: ActionStyle.dangerOutlined,
                    onPressed: busy ? null : () => onAskRemove(record.clientId),
                  ),
              ],
            ],
          ),
        ),
      );
    }

    return _CardFrame(
      problem: false,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.start,
          spacing: Space.sm,
          runSpacing: Space.xs,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$typeLabel · $vehicleName', style: reading(22, height: 1.15, color: signal.ink)),
                Text(matchBits, style: sans(13, color: signal.muted)),
              ],
            ),
            StatusTag(strings.likelyDuplicate, icon: SignalIcons.alert, warning: true),
          ],
        ),
        Text(strings.duplicateReason, style: sans(14, color: signal.muted)),
        LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide = constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(340);
            if (!sideBySide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Space.sm,
                children: [entryBox(pair.first, firstFiles), entryBox(pair.second, secondFiles)],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Space.sm,
              children: [
                Expanded(child: entryBox(pair.first, firstFiles)),
                Expanded(child: entryBox(pair.second, secondFiles)),
              ],
            );
          },
        ),
        ActionButton(label: strings.keepBoth, style: ActionStyle.filled, onPressed: busy ? null : onKeepBoth),
      ],
    );
  }

  Widget _compareLine(Signal signal, String label, String value) => Text.rich(
    TextSpan(
      style: sans(13, height: 1.3, color: signal.ink),
      children: [
        TextSpan(
          text: '$label: ',
          style: sans(13, color: signal.muted),
        ),
        TextSpan(
          text: value,
          style: sans(13, weight: FontWeight.w600, color: signal.ink),
        ),
      ],
    ),
  );
}

String _recordTypeLabel(LocalRecord record, Strings strings) {
  if (record.noteJson != null) return strings.note;
  if (record.chargingJson != null) return strings.charging;
  if (record.fuelJson != null) return strings.fuel;
  if (record.visit case final visit?) return visitKind(visit.category, strings);
  if (record.expense case final expense?) return expense.title(strings);
  return strings.odometerReading;
}

String _recordHeadline(LocalRecord record, Strings strings, Formats formats) {
  if (!record.readable) return strings.unreadableEntry;
  if (record.fuel case final fuel?) return '${strings.fuel} · ${fuelSummary(record, fuel, strings, formats)}';
  if (record.chargingJson != null) return '${strings.charging} · ${record.sessionSummary(strings, formats)}';
  if (record.visit != null) return [record.description, record.visitPrice(strings, formats)].join(' · ');
  if (record.expense case final expense?) return '${expense.title(strings)} · ${record.paid(formats)}';
  if (record.noteJson != null) return record.notes.isNotEmpty ? record.notes : strings.note;
  final odo = record.odometer(formats);
  return odo == null ? strings.odometerReading : formats.odometerText(odo);
}

String? _recordCost(LocalRecord record, Strings strings, Formats formats) {
  if (record.totalAmount == null) return null;
  final amount = Decimal.parse(record.totalAmount!);
  if (amount == Decimal.zero) return strings.visitFree;
  return visitMoney(amount, record.currency, formats);
}

String _gapLabel(Duration gap, Strings strings) {
  if (gap.inMinutes < 1) return strings.duplicateSameTime;
  if (gap.inMinutes < 60) return strings.duplicateMinutesApart(gap.inMinutes);
  return strings.duplicateHoursApart(gap.inHours);
}

String _fieldLabel(AffectedField field, Strings strings) => switch (field) {
  AffectedField.vehicle => strings.fieldVehicle,
  AffectedField.currency => strings.fieldCurrency,
  AffectedField.amount => strings.fieldAmount,
  AffectedField.reading => strings.fieldReading,
  AffectedField.dateTime => strings.fieldDateTime,
  AffectedField.fuel => strings.fieldFuel,
  AffectedField.charging => strings.fieldCharging,
  AffectedField.maintenance => strings.fieldMaintenance,
  AffectedField.expense => strings.fieldExpense,
  AffectedField.notes => strings.fieldNotes,
  AffectedField.relatedRecord => strings.fieldRelatedRecord,
  AffectedField.submissionId => strings.fieldSubmissionId,
  AffectedField.access => strings.fieldAccess,
  AffectedField.session => strings.fieldSession,
  AffectedField.fileSize => strings.fieldFileSize,
  AffectedField.fileType => strings.fieldFileType,
  AffectedField.storedFile => strings.fieldStoredFile,
  AffectedField.fileId => strings.fieldFileId,
  AffectedField.recordDetails => strings.fieldRecordDetails,
};

String _effectLabel(ProvisionalEffect effect, Strings strings, int waitingFiles) => switch (effect) {
  ProvisionalEffect.localHistory => strings.effectHistory,
  ProvisionalEffect.spending => strings.effectSpending,
  ProvisionalEffect.fuelEfficiency => strings.effectFuelEfficiency,
  ProvisionalEffect.chargingEfficiency => strings.effectChargingEfficiency,
  ProvisionalEffect.vehicleDistance => strings.effectDistance,
  ProvisionalEffect.waitingFiles => strings.effectWaitingFiles(waitingFiles),
  ProvisionalEffect.localFileOnly => strings.effectLocalFileOnly,
  ProvisionalEffect.separateEdit => strings.effectSeparateEdit,
};

String _recordRefusalReason(LocalRecord record, Strings strings) {
  final fields = record.errorFields;
  return switch (record.lastError) {
    'vehicle_archived' => strings.refusedArchived,
    ApiFailure.notFound => strings.refusedNotFound,
    'currency_mismatch' => strings.expenseCurrencyChanged,
    ApiFailure.permissionDenied => strings.refusedAccess,
    ApiFailure.notAuthenticated => strings.refusedSession,
    'conflict' => strings.refusedConflictHelp,
    'invalid' when fields.contains('currency') => strings.expenseCurrencyChanged,
    'invalid' when fields.contains('vehicle_id') => strings.refusedPowertrain,
    'invalid' when fields.any((f) => f.contains('related_id')) => strings.refusedRelated,
    'invalid' => strings.refusedFields,
    _ => strings.refusedOther,
  };
}

String _fileRefusalReason(LocalAttachment file, Strings strings) => switch (file.lastError) {
  'vehicle_archived' => strings.refusedArchived,
  ApiFailure.notFound => strings.refusedNotFound,
  ApiFailure.permissionDenied => strings.fileRefusedAccess,
  ApiFailure.notAuthenticated => strings.refusedSession,
  ApiFailure.fileTooLarge => strings.fileRefusedLarge,
  SyncEngine.fileMissing => strings.fileLost,
  'conflict' => strings.refusedFileConflict,
  _ => strings.fileRefused,
};
