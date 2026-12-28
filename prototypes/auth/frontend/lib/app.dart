import 'package:material_ui/material_ui.dart';

import 'auth_controller.dart';

const _messages = <String, String>{
  'access_denied': 'Sign-in was cancelled. You can try again.',
  'not_allowed': 'Your Pocket ID account is not allowed to use this garage. Ask the person who runs it.',
  'account_disabled': 'This Odometrix account is disabled.',
  'provider_unavailable': 'Pocket ID is not answering. Try again in a moment. Existing sessions still work.',
  'provider_misconfigured': 'Sign-in is not set up correctly on this server.',
  'provider_error': 'Pocket ID could not complete the sign-in. Try again.',
  'invalid_state': 'That sign-in attempt expired. Start again.',
  'invalid_response': 'The sign-in response could not be verified. Try again.',
  'different_account':
      'That was a different account. You are still signed in as before.',
  'reauthentication_failed': 'Pocket ID did not confirm a fresh sign-in.',
  'reauthentication_required': 'Confirm it is you, then try again.',
  'invalid_recovery_link': 'This recovery link is used, expired or not valid.',
  'session_ended': 'Your session ended. Sign in again to continue.',
  'signed_out': 'You are signed out.',
  'signed_out_provider_unavailable': 'You are signed out of Odometrix. Pocket ID did not answer, so you may still be signed in there.',
  'server_unreachable': 'Odometrix is not answering. Your draft is kept here.',
  'saved': 'Saved.',
  'others_revoked': 'Other devices are signed out.',
};

ThemeData _theme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  // Signal orange values from docs/design/odometrix-signal.html.
  final scheme = dark
      ? const ColorScheme.dark(
          primary: Color(0xffff7433),
          onPrimary: Color(0xff1c0a02),
          surface: Color(0xff161616),
          onSurface: Color(0xfff5f4f2),
          surfaceContainer: Color(0xff212121),
          outline: Color(0xffaaa8a5),
        )
      : const ColorScheme.light(
          primary: Color(0xffc04405),
          onPrimary: Color(0xffffffff),
          surface: Color(0xffeef0f1),
          onSurface: Color(0xff141618),
          surfaceContainer: Color(0xffffffff),
          outline: Color(0xff565c61),
        );
  return ThemeData(colorScheme: scheme, fontFamily: 'Roboto');
}

class AuthPrototypeApp extends StatelessWidget {
  const AuthPrototypeApp({super.key, required this.controller});

  final AuthController controller;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Odometrix sign-in prototype',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    onGenerateRoute: (settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => AuthGate(
        controller: controller,
        path: Uri.parse(settings.name ?? '/').path,
      ),
    ),
    // Without this, a deep link such as /settings/devices builds one page per path segment.
    onGenerateInitialRoutes: (name) => [
      MaterialPageRoute<void>(
        settings: RouteSettings(name: name),
        builder: (_) =>
            AuthGate(controller: controller, path: Uri.parse(name).path),
      ),
    ],
  );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.controller, required this.path});

  final AuthController controller;
  final String path;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  Text(
                    'Odometrix',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  if (controller.notice case final code?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _messages[code] ?? 'Something went wrong. Try again.',
                      ),
                    ),
                  ..._content(),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _content() {
    switch (controller.stage) {
      case AuthStage.loading:
        return const [Text('Checking your session')];
      case AuthStage.leaving:
        return const [Text('Opening Pocket ID')];
      case AuthStage.unreachable:
        return [
          const Text('Odometrix is not answering.'),
          FilledButton(
            onPressed: controller.refresh,
            child: const Text('Try again'),
          ),
        ];
      case AuthStage.signedOut:
        return [
          if (controller.recoveryToken != null)
            FilledButton(
              onPressed: controller.redeemRecovery,
              child: const Text('Use recovery link'),
            )
          else
            _SignIn(controller: controller),
        ];
      case AuthStage.signedIn:
        return [
          if (controller.recoveryToken != null)
            const Text('Sign out before using a recovery link.'),
          _Home(
            key: ValueKey(controller.account!.id),
            controller: controller,
            path: path,
          ),
        ];
    }
  }
}

class _SignIn extends StatefulWidget {
  const _SignIn({required this.controller});

  final AuthController controller;

  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  bool _shared = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      if (widget.controller.draft != null)
        const Text(
          'Unsaved changes are kept on this device. Sign in with the same account to get them back.',
        ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('This is a shared device'),
        value: _shared,
        onChanged: (value) => setState(() => _shared = value ?? false),
      ),
      FilledButton(
        onPressed: () => widget.controller.signIn(sharedDevice: _shared),
        child: const Text('Sign in with Pocket ID'),
      ),
    ],
  );
}

class _Home extends StatefulWidget {
  const _Home({super.key, required this.controller, required this.path});

  final AuthController controller;
  final String path;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  late final _name = TextEditingController(
    text: controller.ownDraft?.text ?? controller.garageName,
  );

  AuthController get controller => widget.controller;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _signOut({required bool alsoProvider}) async {
    if (controller.ownDraft != null) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard unsaved changes?'),
          content: const Text('Signing out removes them from this device.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard and sign out'),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }
    await controller.signOut(alsoProvider: alsoProvider);
  }

  @override
  Widget build(BuildContext context) {
    final account = controller.account!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Text('Signed in as ${account.displayName}'),
        Text('Session: ${account.sessionKind}. Page: ${widget.path}'),
        if (controller.hasForeignDraft)
          const Text(
            'Unsaved changes from another account stay locked on this device.',
          ),
        if (account.sessionKind != 'recovery') ...[
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Garage name',
              border: OutlineInputBorder(),
            ),
            onChanged: controller.editDraft,
          ),
          FilledButton(
            onPressed: () => controller.saveGarage(_name.text),
            child: const Text('Save'),
          ),
          OutlinedButton(
            onPressed: controller.revokeOthers,
            child: const Text('Sign out other devices'),
          ),
          if (controller.notice == 'reauthentication_required')
            FilledButton(
              onPressed: () => controller.signIn(reauthenticate: true),
              child: const Text('Confirm with Pocket ID'),
            ),
        ],
        OutlinedButton(
          onPressed: () => _signOut(alsoProvider: false),
          child: const Text('Sign out'),
        ),
        if (account.sessionKind != 'recovery')
          TextButton(
            onPressed: () => _signOut(alsoProvider: true),
            child: const Text('Sign out of Pocket ID too'),
          ),
      ],
    );
  }
}
