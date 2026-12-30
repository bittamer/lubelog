import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/appearance.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../app/platform/page.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/l10n/units.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_store.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../garage/data/garage_repository.dart';
import '../../notifications/domain/notification_preferences.dart';
import '../../sync/domain/sync_controller.dart';
import '../../sync/presentation/sync_indicator.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final auth = ref.watch(authControllerProvider);
    final units = ref.watch(unitsProvider);
    final account = auth is SignedIn ? auth.user.id : null;
    final garage = account == null ? null : ref.watch(personalGarageProvider(account)).value;
    final activeVehicles = ref.watch(vehiclesProvider);
    final chosenVehicle = ref.watch(chosenVehicleProvider);
    final documentTarget = chosenVehicle ?? (activeVehicles.length == 1 ? activeVehicles.single : null);
    final cached = (ref.watch(syncCountsProvider).value ?? noCounts).cached;
    final formats = ref.watch(formatsProvider);
    const gap = SizedBox(height: Space.lg);
    return PageBody(
      children: [
        PageTitle(strings.settings),
        const SizedBox(height: 14),
        if (auth is SignedIn) _AccountPanel(auth.user),
        SectionTitle(strings.displayAndUnits),
        gap,
        const AppearancePicker(),
        gap,
        SegmentedChoice(
          label: strings.language,
          options: {const Locale('en'): 'English', const Locale('id'): 'Bahasa Indonesia'},
          selected: ref.watch(languageProvider),
          onSelected: (language) {
            ref.read(languageProvider.notifier).choose(language);
            // Messages follow the language too. Without a connection they do so after the next change.
            if (account != null && (ref.read(chosenNotificationsProvider)?.ntfyEnabled ?? false)) {
              unawaited(ref.read(notificationPreferencesProvider(account).notifier).change({}).catchError((_) {}));
            }
          },
        ),
        gap,
        Row(
          spacing: Space.md,
          children: [
            Expanded(
              child: SegmentedChoice(
                label: strings.distance,
                options: const {DistanceUnit.km: 'km', DistanceUnit.mi: 'mi'},
                selected: units.distance,
                onSelected: ref.read(unitsProvider.notifier).chooseDistance,
              ),
            ),
            Expanded(
              child: SegmentedChoice(
                label: strings.volume,
                options: {VolumeUnit.litre: 'L', VolumeUnit.gallon: strings.gallonUs},
                selected: units.volume,
                onSelected: ref.read(unitsProvider.notifier).chooseVolume,
              ),
            ),
          ],
        ),
        gap,
        _Examples(currency: garage?.currency ?? 'IDR'),
        const SizedBox(height: Space.sm),
        Text(strings.exampleNote, style: sans(13, color: Signal.of(context).muted)),
        gap,
        SegmentedChoice(
          label: strings.careStaleAfter,
          options: {for (final days in StaleAfter.choices) days: '$days'},
          selected: ref.watch(staleAfterProvider),
          onSelected: ref.read(staleAfterProvider.notifier).choose,
        ),
        const SizedBox(height: 26),
        if (account != null)
          ActionRow(
            title: strings.yourGarage,
            subtitle: garage == null
                ? strings.garageSettingsHint
                : [garage.name, garage.currency, if (garage.currencyLocked) strings.currencyLocked].join(' · '),
            trailing: SignalIcons.right,
            onPressed: () => openForm(context, Routes.garageSettings, Routes.settings),
          ),
        ActionRow(
          title: strings.documents,
          subtitle: documentTarget != null
              ? '${documentTarget.name} · ${strings.documentsHint}'
              : strings.documentsSettingsHint,
          trailing: SignalIcons.right,
          onPressed: () => context.go(documentTarget != null ? Routes.vehicle(documentTarget.id) : Routes.vehicles),
        ),
        ActionRow(
          title: strings.notifications,
          subtitle: strings.notificationsHint,
          trailing: SignalIcons.right,
          onPressed: () => context.go(Routes.notifications),
        ),
        ActionRow(
          title: strings.syncStorageTitle,
          subtitle: cached > 0 ? strings.cachedFilesSummary(formats.fileSize(cached)) : strings.syncStorageHint,
          trailing: SignalIcons.right,
          onPressed: () => openSheet(context, Sheet.sync, Routes.settings),
        ),
        ActionRow(
          title: strings.sessions,
          subtitle: strings.sessionsHint,
          trailing: SignalIcons.right,
          onPressed: () => context.go(Routes.sessions),
        ),
        if (auth is SignedIn && auth.user.isAdministrator)
          ActionRow(
            title: strings.administration,
            subtitle: strings.administrationHint,
            trailing: SignalIcons.right,
            onPressed: () => visitPage(Routes.administration),
          ),
        ActionRow(
          title: strings.about,
          subtitle: strings.aboutHint,
          trailing: SignalIcons.right,
          onPressed: () => context.go(Routes.about),
        ),
        SizedBox(height: 1, child: ColoredBox(color: Signal.of(context).line)),
        const SizedBox(height: Space.xl),
        if (auth is SignedIn)
          _SignOut(
            key: ValueKey(auth.user.id),
            account: auth.user.id,
            provider: auth.throughProvider ? auth.options.provider : null,
          ),
      ],
    );
  }
}

/// Made-up figures in the chosen language and units, so a change shows its effect at once.
class _Examples extends ConsumerWidget {
  const _Examples({required this.currency});
  final String currency;

  static final _odometer = Decimal.fromInt(18742);
  static final _trip = Decimal.fromInt(454), _fuel = Decimal.fromInt(10);
  static final _drive = Decimal.fromInt(295), _charge = Decimal.fromInt(50);
  static final _spending = Decimal.fromInt(3064000);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final cells = [
      (strings.odometer, formats.distance(_odometer)),
      (strings.fuelEfficiency, formats.fuelEfficiency(_trip, _fuel)!),
      (strings.chargingEfficiency, formats.chargingEfficiency(_drive, _charge)!),
      (strings.spending, formats.money(_spending, currency)),
    ];
    Widget cell((String, String) entry) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(entry.$1, style: sans(13, color: signal.muted)),
            Text(entry.$2, style: reading(22, height: 1.2, color: signal.ink)),
          ],
        ),
      ),
    );
    final line = BorderSide(color: signal.edge);
    return Well(
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Two columns need room for the longest figure at the chosen text size.
          final columns = constraints.maxWidth < MediaQuery.textScalerOf(context).scale(290) ? 1 : 2;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cells.length; i += columns)
                DecoratedBox(
                  decoration: BoxDecoration(border: Border(top: i == 0 ? BorderSide.none : line)),
                  child: columns == 1
                      ? cell(cells[i])
                      : IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: cell(cells[i])),
                              Expanded(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(border: Border(left: line)),
                                  child: cell(cells[i + 1]),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SignOut extends ConsumerStatefulWidget {
  const _SignOut({super.key, required this.provider, required this.account});
  final String account;

  /// The identity provider that opened this session, if one did.
  final String? provider;

  @override
  ConsumerState<_SignOut> createState() => _SignOutState();
}

class _SignOutState extends ConsumerState<_SignOut> {
  bool _busy = false, _provider = false, _confirm = false;
  PendingWork? _work;
  String? _problem, _message;

  bool get _active => mounted && ref.read(accountIdProvider) == widget.account;

  Future<void> _run(Future<void> Function() action, {bool exporting = false}) async {
    final strings = Strings.of(context);
    setState(() {
      _busy = true;
      _problem = _message = null;
    });
    try {
      await action();
    } on ApiFailure {
      _problem = strings.signOutFailed;
    } on OtherAppVersion {
      _problem = strings.otherVersion;
    } on Object {
      _problem = exporting ? strings.exportFailed : strings.syncStorage;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave({bool sync = false, PendingWork? discard}) => _run(() async {
    if (sync) await ref.read(syncProvider(widget.account).notifier).sync(refusedToo: true);
    if (!_active) return;
    _work = await ref.read(authControllerProvider.notifier).signOut(includeProvider: _provider, discard: discard);
    _confirm = false;
    if (mounted && _active && sync) {
      _problem = switch (ref.read(syncProvider(widget.account)).problem) {
        SyncProblem.unreachable => Strings.of(context).syncOffline,
        SyncProblem.storage => Strings.of(context).syncStorage,
        SyncProblem.version => Strings.of(context).otherVersion,
        null => null,
      };
    }
  });

  Future<void> _export() => _run(() async {
    final work = await ref.read(localStoreProvider(widget.account)).pendingWork();
    if (!_active) return;
    _work = work.isEmpty ? null : work;
    if (work.isEmpty) return;
    final bytes = await ref.read(attachmentStoreProvider(widget.account)).exportWork(work);
    if (!mounted || !_active) return;
    saveCopy('odometrix-pending.json', bytes, 'application/json');
    _message = Strings.of(context).exportCheck;
  }, exporting: true);

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    const gap = SizedBox(height: Space.md);
    Widget button(String label, VoidCallback action, [ActionStyle style = ActionStyle.outlined]) =>
        ActionButton(label: label, style: style, onPressed: _busy ? null : action);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_problem case final problem?) ...[Notice(problem, tone: NoticeTone.problem), gap],
        if (_message case final message?) ...[Notice(message, tone: NoticeTone.information), gap],
        if (_work case final work?) ...[
          Notice(_confirm ? strings.discardWarning : strings.pendingWarning, tone: NoticeTone.warning),
          gap,
          FactPanel(
            facts: {
              strings.pendingRecords: '${work.records.length}',
              strings.pendingFiles: '${work.files.length}',
              strings.pendingDrafts: '${work.drafts.length}',
            },
          ),
          gap,
          if (_confirm)
            button(strings.confirmDiscardSignOut, () => _leave(discard: work), ActionStyle.danger)
          else ...[
            if (work.records.isNotEmpty || work.files.isNotEmpty) ...[
              button(strings.syncSignOut, () => _leave(sync: true), ActionStyle.filled),
              gap,
            ],
            button(strings.exportPending, _export),
            gap,
            button(strings.discardSignOut, () => setState(() => _confirm = true), ActionStyle.dangerOutlined),
          ],
          gap,
          button(
            strings.cancel,
            () => setState(() {
              _work = null;
              _confirm = false;
              _message = _problem = null;
            }),
          ),
        ] else ...[
          button(_busy ? strings.signingOut : strings.signOut, () {
            _provider = false;
            _leave();
          }),
          if (widget.provider case final provider?) ...[
            gap,
            button(strings.signOutProvider(provider), () {
              _provider = true;
              _leave();
            }),
            gap,
            Text(strings.signOutProviderHelp(provider), style: sans(14, color: Signal.of(context).muted)),
          ],
        ],
      ],
    );
  }
}

class _AccountPanel extends StatelessWidget {
  const _AccountPanel(this.user);
  final User user;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: signal.panel,
        borderRadius: Radii.panel,
        border: Border.all(color: signal.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.signedInAs, style: sans(13, color: signal.muted)),
            const SizedBox(height: 3),
            Text(user.displayName.isEmpty ? user.username : user.displayName, style: reading(30, color: signal.ink)),
            const SizedBox(height: 13),
            _row(signal, strings.username, user.username),
            if (user.isAdministrator) _row(signal, strings.role, strings.roleAdministrator),
          ],
        ),
      ),
    );
  }

  Widget _row(Signal signal, String label, String value) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: signal.line)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: MergeSemantics(
        // A long value moves below its label instead of squeezing it.
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 14,
          children: [
            Text(label, style: sans(15, color: signal.muted)),
            Text(
              value,
              style: sans(15, weight: FontWeight.w600, color: signal.ink),
            ),
          ],
        ),
      ),
    ),
  );
}
