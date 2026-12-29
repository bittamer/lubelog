import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/appearance.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/wordmark.dart';
import '../../../app/router.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/l10n/generated/strings.dart';
import 'auth_controller.dart';
import 'ignition_dial.dart';

/// Where an operator's recovery link leads. Nothing in the app does. Opening it changes nothing,
/// because link previews and scanners open links too.
class RecoveryScreen extends ConsumerStatefulWidget {
  const RecoveryScreen({super.key, required this.token});
  final String token;

  @override
  ConsumerState<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends ConsumerState<RecoveryScreen> {
  late bool _spent = widget.token.isEmpty;
  bool _busy = false, _failed = false;

  Future<void> _use() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await ref.read(authControllerProvider.notifier).recover(widget.token);
      // Replace the link in the browser's history. It no longer works.
      if (mounted) Router.neglect(context, () => context.go(Routes.home));
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failed = failure.code == ApiFailure.unreachable;
        _spent = !_failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final tight = MediaQuery.sizeOf(context).height < 600;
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
            strings.recoverTitle,
            style: sans(24, weight: FontWeight.w600, height: 1.2, color: signal.ink),
          ),
        ),
        if (_spent) ...[
          const SizedBox(height: 14),
          Notice(strings.recoverInvalid, tone: NoticeTone.problem),
          const SizedBox(height: 20),
          ActionButton(
            label: strings.goToSignIn,
            style: ActionStyle.outlined,
            onPressed: () => Router.neglect(context, () => context.go(Routes.home)),
          ),
        ] else ...[
          const SizedBox(height: 6),
          Text(strings.recoverHelp, style: sans(15, color: signal.muted)),
          if (_failed) ...[const SizedBox(height: 14), Notice(strings.signInUnreachable, tone: NoticeTone.problem)],
          const SizedBox(height: Space.lg),
          ActionButton(label: _busy ? strings.recoverUsing : strings.recoverUse, onPressed: _busy ? null : _use),
        ],
      ],
    );
  }
}
