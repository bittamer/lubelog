import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/badge.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../auth/presentation/confirm_identity.dart';

/// Keyed by account, so nobody sees the previous person's devices.
final _sessionsProvider = FutureProvider.autoDispose.family<List<ActiveSession>, String>(
  (ref, account) => ref.watch(authRepositoryProvider).sessions(),
);

/// Where this account is signed in, and its password.
class SessionsScreen extends ConsumerStatefulWidget {
  const SessionsScreen({super.key, this.outcome});

  /// What came of a visit to the identity provider to confirm who is here.
  final String? outcome;

  @override
  ConsumerState<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends ConsumerState<SessionsScreen> {
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _endOthers = true, _busy = false, _passwordRefused = false;

  /// Takes the place of what the address says once something was done here.
  (String Function(Strings), NoticeTone)? _notice;

  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  void dispose() {
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, {required String Function(Strings) done}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
      _passwordRefused = false;
    });
    try {
      final confirmed = await withRecentProof(context, ref, Routes.sessions, action);
      _notice = confirmed
          ? (done, NoticeTone.information)
          : ((strings) => strings.confirmCancelled, NoticeTone.information);
    } on ApiFailure catch (failure) {
      _passwordRefused = failure.fields.contains('new_password');
      if (!_passwordRefused) _notice = ((strings) => strings.changeFailed, NoticeTone.problem);
    }
    if (!mounted) return;
    if (ref.read(authControllerProvider) case SignedIn(:final user)) ref.invalidate(_sessionsProvider(user.id));
    setState(() => _busy = false);
  }

  Future<void> _end(ActiveSession session, String name) => _run(() async {
    try {
      await _repository.endSession(session.id);
    } on ApiFailure catch (failure) {
      // It ended by itself in the meantime, which is what was asked for.
      if (failure.code != ApiFailure.notFound) rethrow;
    }
  }, done: (strings) => strings.sessionEndedThere(name));

  void _changePassword() {
    if (_password.text.isEmpty) return _passwordFocus.requestFocus();
    final password = _password.text, endOthers = _endOthers;
    _run(() async {
      await _repository.changePassword(password, endOthers: endOthers);
      if (mounted) _password.clear();
    }, done: (strings) => strings.passwordChanged);
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final auth = ref.watch(authControllerProvider);
    if (auth is! SignedIn) return const SizedBox.shrink();
    final notice = switch (_notice) {
      (final text, final tone) => (text(strings), tone),
      null when _busy => null,
      null => confirmationNotice(strings, auth.options, widget.outcome),
    };
    return PageBody(
      children: [
        BackLink(strings.settings, onPressed: () => context.go(Routes.settings)),
        PageTitle(strings.sessions),
        if (notice case (final text, final tone)) ...[const SizedBox(height: 14), Notice(text, tone: tone)],
        SectionTitle(strings.signedInDevices),
        const SizedBox(height: Space.md),
        ..._devices(strings, auth),
        if (auth.canUsePassword) ...[
          SectionTitle(strings.changePassword),
          const SizedBox(height: Space.md),
          LabelledField(
            label: strings.newPassword,
            controller: _password,
            focusNode: _passwordFocus,
            autofillHint: AutofillHints.newPassword,
            textInputAction: TextInputAction.done,
            secret: true,
            problem: _passwordRefused ? strings.newPasswordRefused : null,
            onSubmitted: _changePassword,
          ),
          const SizedBox(height: 6),
          Text(strings.newPasswordHint, style: sans(13, color: Signal.of(context).muted)),
          const SizedBox(height: Space.sm),
          TickRow(
            label: strings.alsoEndOthers,
            value: _endOthers,
            onChanged: (value) => setState(() => _endOthers = value),
          ),
          const SizedBox(height: Space.sm),
          ActionButton(
            label: strings.changePassword,
            style: ActionStyle.outlined,
            onPressed: _busy ? null : _changePassword,
          ),
        ],
      ],
    );
  }

  List<Widget> _devices(Strings strings, SignedIn auth) {
    final signal = Signal.of(context);
    final loading = ref.watch(_sessionsProvider(auth.user.id));
    final sessions = loading.value;
    if (sessions == null) {
      if (loading.isLoading) return [Text(strings.openingSessions, style: sans(15, color: signal.muted))];
      return [
        Notice(strings.sessionsUnreachable, tone: NoticeTone.problem),
        const SizedBox(height: Space.md),
        ActionButton(
          label: strings.tryAgain,
          style: ActionStyle.outlined,
          onPressed: () => ref.invalidate(_sessionsProvider(auth.user.id)),
        ),
      ];
    }
    return [
      DecoratedBox(
        decoration: BoxDecoration(
          color: signal.panel,
          borderRadius: Radii.panel,
          border: Border.all(color: signal.line),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, session) in sessions.indexed)
                _Device(
                  session,
                  provider: auth.options.provider,
                  line: index > 0,
                  onEnd: _busy ? null : (name) => _end(session, name),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: Space.md),
      if (sessions.every((session) => session.isCurrent))
        Text(strings.onlyThisDevice, style: sans(15, color: signal.muted))
      else
        ActionButton(
          label: strings.endOtherSessions,
          style: ActionStyle.outlined,
          onPressed: _busy
              ? null
              : () => _run(_repository.endOtherSessions, done: (strings) => strings.otherSessionsEnded),
        ),
    ];
  }
}

class _Device extends ConsumerWidget {
  const _Device(this.session, {required this.provider, required this.line, required this.onEnd});
  final ActiveSession session;
  final String? provider;
  final bool line;
  final void Function(String name)? onEnd;

  /// The server names devices in English, as "Chrome on Android".
  String _name(Strings strings) => switch (session.deviceLabel.split(' on ')) {
    [''] => strings.unknownDevice,
    [final browser, final system] => strings.browserOn(browser, system),
    _ => session.deviceLabel,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final name = _name(strings);
    final handheld = session.deviceLabel.contains(RegExp('Android|iPhone|iPad'));
    final small = sans(13, color: signal.muted);
    final method = switch (session.method) {
      SessionMethod.oidc => provider ?? '',
      SessionMethod.recovery => strings.recoveryLink,
      _ => strings.password,
    };
    final seen = session.isCurrent
        ? strings.activeNow
        : strings.lastSeen(ref.watch(formatsProvider).moment(session.lastSeenAt));
    final facts = MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: sans(15, weight: FontWeight.w600, height: 1.25, color: signal.ink),
          ),
          Text(method, style: small),
          Text(seen, style: small),
          if (session.isCurrent || session.isSharedDevice)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (session.isCurrent) SignalBadge(strings.thisDevice),
                  if (session.isSharedDevice) SignalBadge(strings.sharedDevice),
                ],
              ),
            ),
        ],
      ),
    );
    final end = session.isCurrent
        ? null
        : Semantics(
            label: strings.endSessionOf(name),
            button: true,
            excludeSemantics: true,
            onTap: onEnd == null ? null : () => onEnd!(name),
            child: TextButton(
              onPressed: onEnd == null ? null : () => onEnd!(name),
              style: ButtonStyle(
                minimumSize: const WidgetStatePropertyAll(Size(touchTarget, touchTarget)),
                padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
                foregroundColor: WidgetStatePropertyAll(signal.action),
                overlayColor: WidgetStatePropertyAll(signal.action.withValues(alpha: .1)),
                textStyle: WidgetStatePropertyAll(sans(14, weight: FontWeight.w600)),
                shape: WidgetStateProperty.resolveWith(
                  (states) => RoundedRectangleBorder(
                    borderRadius: Radii.control,
                    side: states.contains(WidgetState.focused)
                        ? BorderSide(color: signal.ink, width: 2)
                        : BorderSide.none,
                  ),
                ),
              ),
              child: Text(strings.endSession),
            ),
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: line ? Border(top: BorderSide(color: signal.line)) : null,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Beside the name while both fit, below it otherwise.
          final beside = constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(290);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SignalIcon(handheld ? SignalIcons.phone : SignalIcons.screen, size: 26, color: signal.action),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      facts,
                      if (!beside && end != null) Transform.translate(offset: const Offset(-10, 6), child: end),
                    ],
                  ),
                ),
                if (beside && end != null) Transform.translate(offset: const Offset(10, -8), child: end),
              ],
            ),
          );
        },
      ),
    );
  }
}
