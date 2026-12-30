import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/form_frame.dart';
import '../../../app/router.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../garage/data/garage_repository.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicles.dart';

/// Edit the signed-in account's personal garage name and (until locked) its currency.
class GarageSettingsScreen extends ConsumerStatefulWidget {
  const GarageSettingsScreen({super.key, required this.state});
  final GoRouterState state;

  @override
  ConsumerState<GarageSettingsScreen> createState() => _GarageSettingsScreenState();
}

class _GarageSettingsScreenState extends ConsumerState<GarageSettingsScreen> {
  static const _commonCurrencies = ['IDR', 'USD', 'EUR', 'GBP', 'SGD', 'MYR', 'JPY', 'AUD'];

  final _name = TextEditingController();
  final _currency = TextEditingController();

  String? _loadedGarageId;
  bool _dirty = false;
  bool _busy = false;
  bool _saved = false;
  String? _nameProblem;
  String? _currencyProblem;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(accountIdProvider) case final account?) {
        unawaited(ref.read(personalGarageProvider(account).notifier).refresh().then((_) {}, onError: (_) {}));
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _currency.dispose();
    super.dispose();
  }

  void _syncFields(Garage garage) {
    if (_loadedGarageId == garage.id && _dirty) return;
    _loadedGarageId = garage.id;
    _name.text = garage.name;
    _currency.text = garage.currency;
  }

  Future<void> _save(String account, Garage garage) async {
    if (_busy) return;
    final strings = Strings.of(context);
    final name = _name.text.trim();
    final currency = _currency.text.trim().toUpperCase();

    String? nameProblem;
    if (name.isEmpty) {
      nameProblem = strings.garageNameMissing;
    } else if (name.runes.length > 80) {
      nameProblem = strings.garageNameTooLong;
    }

    String? currencyProblem;
    if (!garage.currencyLocked && !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      currencyProblem = strings.currencyInvalid;
    }

    if (nameProblem != null || currencyProblem != null) {
      setState(() {
        _nameProblem = nameProblem;
        _currencyProblem = currencyProblem;
        _problem = null;
        _saved = false;
      });
      return;
    }

    setState(() {
      _busy = true;
      _nameProblem = null;
      _currencyProblem = null;
      _problem = null;
      _saved = false;
    });

    try {
      final updated = await ref
          .read(personalGarageProvider(account).notifier)
          .updateSettings(name: name, currency: garage.currencyLocked ? null : currency);
      if (!mounted) return;
      _dirty = false;
      _name.text = updated.name;
      _currency.text = updated.currency;
      unawaited(ref.read(syncProvider(account).notifier).sync(pull: false));
      if (openedFrom(widget.state) != null) {
        closeForm(context, widget.state, Routes.settings);
      } else {
        setState(() {
          _busy = false;
          _saved = true;
        });
      }
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      final refreshed = ref.read(personalGarageProvider(account)).value ?? garage;
      setState(() {
        _busy = false;
        if (failure.code == ApiFailure.currencyLocked) {
          _currency.text = refreshed.currency;
          _problem = strings.currencyLockedHelp(refreshed.currency);
        } else if (failure.code == ApiFailure.permissionDenied) {
          _problem = strings.garageOwnerOnly;
        } else if (failure.code == 'invalid') {
          if (failure.fields.contains('name')) _nameProblem = strings.garageNameTooLong;
          if (failure.fields.contains('currency')) _currencyProblem = strings.currencyInvalid;
          if (_nameProblem == null && _currencyProblem == null) _problem = strings.checkFields;
        } else {
          _problem = strings.garageSaveOffline;
        }
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _problem = strings.garageSaveOffline;
      });
    }
  }

  String _roleLabel(GarageRole role, Strings strings) => switch (role) {
    GarageRole.owner => strings.roleOwner,
    GarageRole.member => strings.roleMember,
    GarageRole.viewer => strings.roleViewer,
  };

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountIdProvider);
    if (account == null) return ColoredBox(color: Signal.of(context).surface);
    final strings = Strings.of(context);
    final signal = Signal.of(context);
    final garageState = ref.watch(personalGarageProvider(account));
    final garage = garageState.value;
    if (garage != null) _syncFields(garage);
    final isOwner = garage?.role == GarageRole.owner;
    const gap = SizedBox(height: Space.lg);

    return FormFrame(
      title: strings.yourGarage,
      onClose: () => closeForm(context, widget.state, Routes.settings),
      action: garage != null && isOwner
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_problem case final problem?) ...[
                  Notice(problem, tone: NoticeTone.problem),
                  const SizedBox(height: 10),
                ],
                ActionButton(
                  label: _busy ? strings.saving : strings.saveChanges,
                  onPressed: _busy ? null : () => _save(account, garage),
                ),
              ],
            )
          : null,
      children: [
        if (garage == null) ...[
          if (garageState.isLoading)
            Text(strings.opening, style: sans(15, color: signal.muted))
          else ...[
            Notice(strings.garageUnreachable, tone: NoticeTone.problem),
            const SizedBox(height: Space.md),
            ActionButton(
              label: strings.tryAgain,
              style: ActionStyle.outlined,
              onPressed: () => ref.invalidate(personalGarageProvider(account)),
            ),
          ],
        ] else ...[
          if (_saved) ...[Notice(strings.garageSaved, tone: NoticeTone.information), gap],
          FactPanel(facts: {strings.yourRole: _roleLabel(garage.role, strings)}),
          gap,
          if (!isOwner) ...[
            FactPanel(
              facts: {
                strings.garageName: garage.name,
                strings.currency: garage.currencyLocked
                    ? '${garage.currency} · ${strings.currencyLocked}'
                    : garage.currency,
              },
            ),
            gap,
            Notice(strings.garageOwnerOnly, tone: NoticeTone.information),
            if (garage.currencyLocked) ...[
              const SizedBox(height: Space.md),
              Notice(strings.currencyLockedHelp(garage.currency), tone: NoticeTone.information),
            ],
          ] else ...[
            LabelledField(
              label: strings.garageName,
              controller: _name,
              capitalization: TextCapitalization.words,
              problem: _nameProblem,
              onChanged: () => setState(() {
                _dirty = true;
                _nameProblem = null;
                _problem = null;
                _saved = false;
              }),
              onSubmitted: garage.currencyLocked ? () => _save(account, garage) : null,
            ),
            gap,
            if (garage.currencyLocked) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: signal.panel,
                  borderRadius: Radii.panel,
                  border: Border.all(color: signal.line),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 12),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: Space.md,
                    runSpacing: Space.xs,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(strings.currency, style: sans(13, color: signal.muted)),
                          Text(garage.currency, style: reading(24, color: signal.ink)),
                        ],
                      ),
                      StatusTag(strings.currencyLocked, icon: SignalIcons.lock),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.md),
              Notice(strings.currencyLockedHelp(garage.currency), tone: NoticeTone.information),
            ] else ...[
              LabelledField(
                label: strings.currency,
                controller: _currency,
                capitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                problem: _currencyProblem,
                onChanged: () => setState(() {
                  _dirty = true;
                  _currencyProblem = null;
                  _problem = null;
                  _saved = false;
                }),
                onSubmitted: () => _save(account, garage),
              ),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.xs,
                runSpacing: Space.xs,
                children: [
                  for (final code in _commonCurrencies)
                    _CurrencyChip(
                      code: code,
                      selected: _currency.text.trim().toUpperCase() == code,
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _dirty = true;
                              _currency.text = code;
                              _currencyProblem = null;
                              _problem = null;
                              _saved = false;
                            }),
                    ),
                ],
              ),
              const SizedBox(height: Space.sm),
              Text(strings.currencyHint, style: sans(13, color: signal.muted)),
            ],
          ],
        ],
      ],
    );
  }
}

class _CurrencyChip extends StatelessWidget {
  const _CurrencyChip({required this.code, required this.selected, required this.onPressed});
  final String code;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: onPressed,
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(56, touchTarget)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
          backgroundColor: WidgetStatePropertyAll(selected ? signal.panel : signal.well),
          foregroundColor: WidgetStatePropertyAll(selected ? signal.action : signal.ink),
          overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
          textStyle: WidgetStatePropertyAll(sans(14, weight: FontWeight.w600)),
          shape: WidgetStateProperty.resolveWith(
            (states) => RoundedRectangleBorder(
              borderRadius: Radii.control,
              side: states.contains(WidgetState.focused)
                  ? BorderSide(color: signal.ink, width: 2)
                  : selected
                  ? BorderSide(color: signal.action, width: 1.5)
                  : BorderSide(color: signal.edge),
            ),
          ),
        ),
        child: Text(code),
      ),
    );
  }
}
