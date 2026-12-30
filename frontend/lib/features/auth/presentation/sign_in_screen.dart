import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/appearance.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/wordmark.dart';
import '../../../app/router.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/auth_state.dart';
import 'auth_controller.dart';
import 'ignition_dial.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.notice, this.administrationPage});

  /// Why the last visit to the identity provider ended here, as browser.py and oidc.py name it.
  final String? notice;

  /// Where to go afterwards instead of the app.
  final String? administrationPage;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _signingIn = false, _leaving = false, _sharedDevice = false;
  String Function(Strings)? _problem;

  /// The fields themselves are at fault, rather than the connection.
  bool _wrong = false;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_signingIn || _leaving) return;
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      _show((strings) => strings.signInIncomplete, wrong: true);
      (_username.text.trim().isEmpty ? _usernameFocus : _passwordFocus).requestFocus();
      return;
    }
    setState(() {
      _signingIn = true;
      _problem = null;
      _wrong = false;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .signIn(_username.text.trim(), _password.text, sharedDevice: _sharedDevice);
      TextInput.finishAutofillContext(); // Lets the browser offer to save the password.
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      _signingIn = false;
      switch (failure.code) {
        case ApiFailure.invalidCredentials:
          _show((strings) => strings.signInWrong, wrong: true);
          _password.selection = TextSelection(baseOffset: 0, extentOffset: _password.text.length);
          _passwordFocus.requestFocus();
        case ApiFailure.passwordSignInDisabled:
          _show((strings) => strings.passwordOff);
        case ApiFailure.unreachable:
          _show((strings) => strings.signInUnreachable);
        default:
          _show((strings) => strings.signInFailed);
      }
    }
  }

  Future<void> _openProvider() async {
    if (_signingIn || _leaving) return;
    setState(() {
      _leaving = true;
      _problem = null;
      _wrong = false;
    });
    try {
      // Stay busy afterwards. The browser is on its way to another page.
      await ref
          .read(authControllerProvider.notifier)
          .openProvider(
            widget.administrationPage ?? ref.read(requestedPageProvider).address,
            sharedDevice: _sharedDevice,
          );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      _leaving = false;
      _show(switch (failure.code) {
        ApiFailure.providerUnavailable => (strings) => strings.providerDown(_provider),
        ApiFailure.unreachable => (strings) => strings.signInUnreachable,
        _ => (strings) => strings.signInFailed,
      });
    }
  }

  String get _provider => switch (ref.read(authControllerProvider)) {
    SignedOut(options: SignInOptions(:final provider?)) => provider,
    _ => '',
  };

  void _show(String Function(Strings) problem, {bool wrong = false}) => setState(() {
    _problem = problem;
    _wrong = wrong;
  });

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final auth = ref.watch(authControllerProvider);
    final options = auth is SignedOut ? auth.options : null;
    final provider = options?.provider;
    final allowsPassword = options?.allowsPassword ?? true;
    // Somebody signed in is on the way to another page.
    final busy = _signingIn || _leaving || auth is SignedIn;
    final (String, NoticeTone)? notice = switch (_problem) {
      final problem? => (problem(strings), NoticeTone.problem),
      null when busy => null,
      null => switch (_returned(strings, provider)) {
        null when auth is SignedOut && auth.cleanupFailed => (strings.cleanupFailed, NoticeTone.problem),
        null when auth is SignedOut && auth.sessionEnded => (strings.sessionEnded, NoticeTone.information),
        final returned => returned,
      },
    };
    // An open keyboard, or a phone on its side, needs the room the dial takes.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final tight = MediaQuery.sizeOf(context).height - keyboard < 600;
    // Whoever is typing has chosen the password, so the other way in makes room for the fields.
    final typing = tight && keyboard > 0;
    final showProvider = provider != null && !typing;

    // It counts for both ways in, so it stands before the first one on the screen. While somebody
    // types, both fields and the button need that room. The choice is kept.
    final shared = TickRow(
      label: strings.sharedDeviceChoice,
      hint: strings.sharedDeviceHint,
      value: _sharedDevice,
      onChanged: (value) => setState(() => _sharedDevice = value),
    );

    return PageColumn(
      footer: const [AppearancePicker()],
      children: [
        Padding(
          padding: EdgeInsets.only(top: tight ? 20 : Space.lg),
          child: tight
              ? const Align(alignment: Alignment.centerLeft, child: Wordmark(width: 132))
              : IgnitionDial(running: busy),
        ),
        SizedBox(height: tight ? Space.lg : Space.xl),
        Semantics(
          header: true,
          child: Text(
            strings.signIn,
            style: sans(tight ? 20 : 24, weight: FontWeight.w600, height: 1.2, color: signal.ink),
          ),
        ),
        if (notice case (final text, final tone))
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Notice(text, tone: tone),
          ),
        if (showProvider) ...[
          const SizedBox(height: 14),
          shared,
          const SizedBox(height: Space.md),
          ActionButton(
            label: _leaving ? strings.openingProvider(provider) : strings.signInWith(provider),
            onPressed: busy ? null : _openProvider,
          ),
          if (allowsPassword)
            Padding(padding: const EdgeInsets.only(top: 20), child: _Divided(strings.orPassword))
          else
            Padding(
              padding: const EdgeInsets.only(top: Space.md),
              child: Text(strings.providerHelp(provider), style: sans(14, color: signal.muted)),
            ),
        ],
        if (allowsPassword)
          AutofillGroup(
            key: const ValueKey('password-form'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: showProvider ? Space.md : Space.lg),
                // The fields stay editable while signing in. Making a focused field read-only closes the
                // phone keyboard, and breaks Flutter's web text input when a screen reader is on.
                LabelledField(
                  label: strings.username,
                  controller: _username,
                  focusNode: _usernameFocus,
                  autofillHint: AutofillHints.username,
                  textInputAction: TextInputAction.next,
                  wrong: _wrong,
                ),
                const SizedBox(height: Space.lg),
                LabelledField(
                  label: strings.password,
                  controller: _password,
                  focusNode: _passwordFocus,
                  autofillHint: AutofillHints.password,
                  textInputAction: TextInputAction.done,
                  secret: true,
                  wrong: _wrong,
                  onSubmitted: _submit,
                ),
                if (showProvider || typing)
                  const SizedBox(height: 22)
                else ...[
                  const SizedBox(height: 14),
                  shared,
                  const SizedBox(height: Space.md),
                ],
                ActionButton(
                  label: _signingIn ? strings.signingIn : strings.signIn,
                  style: provider == null ? ActionStyle.filled : ActionStyle.outlined,
                  onPressed: busy ? null : _submit,
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// What to say after coming back from [provider]. An unknown notice says nothing.
  (String, NoticeTone)? _returned(Strings strings, String? provider) {
    if (provider == null) return null;
    const problem = NoticeTone.problem, information = NoticeTone.information;
    return switch (widget.notice) {
      'access_denied' => (strings.providerCancelled(provider), information),
      'not_allowed' => (strings.providerRefused(provider), problem),
      'account_disabled' => (strings.accountDisabled, problem),
      'registration_closed' => (strings.registrationClosed, problem),
      'provider_unavailable' => (strings.providerDown(provider), problem),
      'invalid_state' => (strings.signInExpired, problem),
      'invalid_response' => (strings.providerUnverified(provider), problem),
      'signed_out' => (strings.signedOut, information),
      'provider_still_signed_in' => (strings.providerStillSignedIn(provider), problem),
      _ => null,
    };
  }
}

/// A line with words in the middle.
class _Divided extends StatelessWidget {
  const _Divided(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final line = Expanded(
      child: SizedBox(height: 1, child: ColoredBox(color: signal.line)),
    );
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        spacing: Space.md,
        children: [
          line,
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * .8),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: sans(14, weight: FontWeight.w500, color: signal.muted),
            ),
          ),
          line,
        ],
      ),
    );
  }
}
