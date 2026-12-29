import 'package:decimal/decimal.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/appearance.dart';
import '../../../app/design/controls.dart';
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
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final auth = ref.watch(authControllerProvider);
    final units = ref.watch(unitsProvider);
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
          onSelected: ref.read(languageProvider.notifier).choose,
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
        const _Examples(),
        const SizedBox(height: Space.sm),
        Text(strings.exampleNote, style: sans(13, color: Signal.of(context).muted)),
        const SizedBox(height: 26),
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
        _SignOut(provider: auth is SignedIn && auth.throughProvider ? auth.options.provider : null),
      ],
    );
  }
}

/// Made-up figures in the chosen language and units, so a change shows its effect at once.
class _Examples extends ConsumerWidget {
  const _Examples();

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
      (strings.spending, formats.money(_spending, 'IDR')),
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
  const _SignOut({required this.provider});

  /// The identity provider that opened this session, if one did.
  final String? provider;

  @override
  ConsumerState<_SignOut> createState() => _SignOutState();
}

class _SignOutState extends ConsumerState<_SignOut> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _signOut({bool includeProvider = false}) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await ref.read(authControllerProvider.notifier).signOut(includeProvider: includeProvider);
    } on ApiFailure {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.lg),
            child: Notice(strings.signOutFailed, tone: NoticeTone.problem),
          ),
        ActionButton(
          label: _busy ? strings.signingOut : strings.signOut,
          style: ActionStyle.outlined,
          onPressed: _busy ? null : _signOut,
        ),
        if (widget.provider case final provider?) ...[
          const SizedBox(height: Space.md),
          ActionButton(
            label: strings.signOutProvider(provider),
            style: ActionStyle.outlined,
            onPressed: _busy ? null : () => _signOut(includeProvider: true),
          ),
          const SizedBox(height: Space.md),
          Text(strings.signOutProviderHelp(provider), style: sans(14, color: Signal.of(context).muted)),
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
