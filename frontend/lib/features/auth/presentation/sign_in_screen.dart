import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/appearance.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/wordmark.dart';
import '../../../core/api/api_failure.dart';
import '../domain/auth_state.dart';
import 'auth_controller.dart';
import 'ignition_dial.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _busy = false;
  String? _problem;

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
    if (_busy) return;
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      _show('Enter your username and password.', wrong: true);
      (_username.text.trim().isEmpty ? _usernameFocus : _passwordFocus).requestFocus();
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
      _wrong = false;
    });
    try {
      await ref.read(authControllerProvider.notifier).signIn(_username.text.trim(), _password.text);
      TextInput.finishAutofillContext(); // Lets the browser offer to save the password.
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      _busy = false;
      switch (failure.code) {
        case ApiFailure.invalidCredentials:
          _show('That username and password don’t match. Check both and try again.', wrong: true);
          _password.selection = TextSelection(baseOffset: 0, extentOffset: _password.text.length);
          _passwordFocus.requestFocus();
        case ApiFailure.passwordSignInDisabled:
          _show('Password sign-in is off on this installation.');
        case ApiFailure.unreachable:
          _show('Can’t reach Odometrix. Check your connection and try again.');
        default:
          _show('Odometrix couldn’t sign you in. Try again.');
      }
    }
  }

  void _show(String problem, {bool wrong = false}) => setState(() {
    _problem = problem;
    _wrong = wrong;
  });

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final auth = ref.watch(authControllerProvider);
    final allowsPassword = auth is! SignedOut || auth.allowsPassword;
    final ended = auth is SignedOut && auth.sessionEnded;
    final problem = _problem;
    // An open keyboard, or a phone on its side, needs the room the dial takes.
    final height = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    final tight = height < 600;

    return PageColumn(
      footer: const [AppearancePicker()],
      children: [
        Padding(
          padding: EdgeInsets.only(top: tight ? 20 : Space.lg),
          child: tight
              ? const Align(alignment: Alignment.centerLeft, child: Wordmark(width: 132))
              : IgnitionDial(running: _busy),
        ),
        SizedBox(height: tight ? Space.lg : Space.xl),
        Semantics(
          header: true,
          child: Text(
            'Sign in',
            style: sans(tight ? 20 : 24, weight: FontWeight.w600, height: 1.2, color: signal.ink),
          ),
        ),
        if (problem != null || (ended && !_busy))
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: problem != null
                ? Notice(problem, tone: NoticeTone.problem)
                : const Notice('Your session ended. Sign in again to continue.', tone: NoticeTone.information),
          ),
        if (allowsPassword)
          AutofillGroup(
            key: const ValueKey('password-form'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: Space.lg),
                // The fields stay editable while signing in. Making a focused field read-only closes the
                // phone keyboard, and breaks Flutter's web text input when a screen reader is on.
                LabelledField(
                  label: 'Username',
                  controller: _username,
                  focusNode: _usernameFocus,
                  autofillHint: AutofillHints.username,
                  textInputAction: TextInputAction.next,
                  wrong: _wrong,
                ),
                const SizedBox(height: Space.lg),
                LabelledField(
                  label: 'Password',
                  controller: _password,
                  focusNode: _passwordFocus,
                  autofillHint: AutofillHints.password,
                  textInputAction: TextInputAction.done,
                  secret: true,
                  wrong: _wrong,
                  onSubmitted: _submit,
                ),
                const SizedBox(height: 22),
                ActionButton(label: _busy ? 'Signing in…' : 'Sign in', onPressed: _busy ? null : _submit),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Password sign-in is off on this installation. Ask the person who runs it how to sign in.',
              style: sans(15, color: signal.ink),
            ),
          ),
      ],
    );
  }
}
