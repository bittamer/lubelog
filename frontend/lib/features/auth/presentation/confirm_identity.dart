import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/auth_state.dart';
import 'auth_controller.dart';

/// Run a sensitive [action]. When the server wants recent proof first, ask for it in a sheet over
/// the page at [location] and run the action again. False means the person did not confirm, so
/// nothing happened. Throws [ApiFailure] when the action itself fails.
Future<bool> withRecentProof(
  BuildContext context,
  WidgetRef ref,
  String location,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } on ApiFailure catch (failure) {
    if (failure.code != ApiFailure.reauthenticationRequired) rethrow;
  }
  if (!context.mounted) return false;
  final confirmed = ref.read(_confirmationProvider).begin();
  openSheet(context, Sheet.confirm, location);
  if (!await confirmed) return false;
  await action();
  return true;
}

/// Carries the outcome from the sheet, which has an address of its own, back to whoever opened it.
class _Confirmation {
  Completer<bool>? _waiting;

  Future<bool> begin() {
    settle(confirmed: false);
    return (_waiting = Completer()).future;
  }

  void settle({required bool confirmed}) {
    _waiting?.complete(confirmed);
    _waiting = null;
  }
}

final _confirmationProvider = Provider((ref) => _Confirmation());

/// Asks who is there. Every way out except a correct answer counts as no.
class ConfirmSheet extends ConsumerStatefulWidget {
  const ConfirmSheet({super.key, required this.state});
  final GoRouterState state;

  @override
  ConsumerState<ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends ConsumerState<ConfirmSheet> {
  late final _confirmation = ref.read(_confirmationProvider);

  @override
  void initState() {
    super.initState();
    _confirmation; // Read now, because dispose() may not.
  }

  @override
  void dispose() {
    _confirmation.settle(confirmed: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
    state: widget.state,
    title: (strings) => strings.confirmTitle,
    builder: (context, strings, close) => [
      ConfirmIdentity(
        returnTo: beneathSheet(widget.state),
        onConfirmed: () async {
          _confirmation.settle(confirmed: true);
          close();
        },
      ),
      const SizedBox(height: Space.md),
      ActionButton(label: strings.cancel, style: ActionStyle.outlined, onPressed: close),
    ],
  );
}

/// The ways this account can prove again who it is. A password is checked here. The identity
/// provider needs a visit, after which the page at [returnTo] opens with the outcome.
class ConfirmIdentity extends ConsumerStatefulWidget {
  const ConfirmIdentity({
    super.key,
    required this.returnTo,
    required this.onConfirmed,
    this.label,
    this.busyLabel,
    this.style = ActionStyle.filled,
  });
  final String returnTo;
  final Future<void> Function() onConfirmed;

  /// What the button does once the password is right, when that is more than going on.
  final String? label, busyLabel;
  final ActionStyle style;

  @override
  ConsumerState<ConfirmIdentity> createState() => _ConfirmIdentityState();
}

class _ConfirmIdentityState extends ConsumerState<ConfirmIdentity> {
  final _password = TextEditingController();
  final _focus = FocusNode();
  bool _checking = false, _leaving = false, _wrong = false;
  String Function(Strings)? _problem;

  @override
  void dispose() {
    _password.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _busy => _checking || _leaving;

  Future<void> _submit() async {
    if (_busy) return;
    if (_password.text.isEmpty) return _focus.requestFocus();
    setState(() {
      _checking = true;
      _wrong = false;
      _problem = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).confirm(_password.text);
      await widget.onConfirmed();
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      _wrong = failure.code == ApiFailure.invalidCredentials;
      _problem = _wrong ? (strings) => strings.confirmWrong : (strings) => strings.changeFailed;
      if (_wrong) {
        _password.selection = TextSelection(baseOffset: 0, extentOffset: _password.text.length);
        _focus.requestFocus();
      }
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _openProvider(String provider) async {
    if (_busy) return;
    setState(() {
      _leaving = true;
      _wrong = false;
      _problem = null;
    });
    try {
      // Stay busy afterwards. The browser is on its way to another page.
      await ref.read(authControllerProvider.notifier).openProviderToConfirm(widget.returnTo);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _leaving = false;
        _problem = failure.code == ApiFailure.providerUnavailable
            ? (strings) => strings.providerDown(provider)
            : (strings) => strings.changeFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final auth = ref.watch(authControllerProvider);
    if (auth is! SignedIn) return const SizedBox.shrink();
    final provider = auth.canUseProvider ? auth.options.provider : null;
    final hint = sans(15, color: Signal.of(context).muted);
    if (!auth.canUsePassword && provider == null) {
      return Notice(strings.confirmImpossible, tone: NoticeTone.problem);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(auth.canUsePassword ? strings.confirmPasswordHelp : strings.confirmWithHelp(provider!), style: hint),
        if (_problem case final problem?)
          Padding(
            padding: const EdgeInsets.only(top: Space.md),
            child: Notice(problem(strings), tone: NoticeTone.problem),
          ),
        if (auth.canUsePassword) ...[
          const SizedBox(height: Space.lg),
          LabelledField(
            label: strings.password,
            controller: _password,
            focusNode: _focus,
            autofillHint: AutofillHints.password,
            textInputAction: TextInputAction.done,
            secret: true,
            wrong: _wrong,
            onSubmitted: _submit,
          ),
          const SizedBox(height: Space.md),
          ActionButton(
            label: _checking ? widget.busyLabel ?? strings.confirming : widget.label ?? strings.confirmContinue,
            style: widget.style,
            onPressed: _busy ? null : _submit,
          ),
        ],
        if (provider != null) ...[
          const SizedBox(height: Space.md),
          ActionButton(
            label: _leaving ? strings.openingProvider(provider) : strings.confirmWith(provider),
            style: auth.canUsePassword ? ActionStyle.outlined : ActionStyle.filled,
            onPressed: _busy ? null : () => _openProvider(provider),
          ),
        ],
      ],
    );
  }
}

/// What to say after a visit to the identity provider to confirm. browser.py adds [outcome] to the
/// address. An unknown one says nothing.
(String, NoticeTone)? confirmationNotice(Strings strings, SignInOptions options, String? outcome) {
  const problem = NoticeTone.problem, information = NoticeTone.information;
  final provider = options.provider;
  if (provider == null) return null;
  return switch (outcome) {
    'confirmed' => (strings.confirmed, information),
    'access_denied' => (strings.confirmCancelled, information),
    'different_account' => (strings.confirmDifferent(provider), problem),
    'provider_unavailable' => (strings.providerDown(provider), problem),
    'not_allowed' => (strings.providerRefused(provider), problem),
    'not_reauthenticated' || 'invalid_response' => (strings.providerUnverified(provider), problem),
    _ => null,
  };
}
