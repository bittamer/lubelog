import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/appearance.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/wordmark.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../domain/auth_state.dart';
import 'auth_controller.dart';

/// The first protected screen. The dashboard replaces it once there are vehicles to show.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final AppLifecycleListener _lifecycle;
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authControllerProvider.notifier);
    _lifecycle = AppLifecycleListener(onResume: auth.refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) => auth.refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _signOut() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await ref.read(authControllerProvider.notifier).signOut();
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
    final signal = Signal.of(context);
    final auth = ref.watch(authControllerProvider);
    // The router is already on its way to the sign-in screen.
    if (auth is! SignedIn) return ColoredBox(color: signal.surface);
    return PageColumn(
      footer: [
        const AppearancePicker(),
        if (_failed)
          const Padding(
            padding: EdgeInsets.only(top: Space.lg),
            child: Notice(
              'Can’t reach Odometrix, so you’re still signed in. Try again when you’re connected.',
              tone: NoticeTone.problem,
            ),
          ),
        const SizedBox(height: 20),
        ActionButton(
          label: _busy ? 'Signing out…' : 'Sign out',
          style: ActionStyle.outlined,
          onPressed: _busy ? null : _signOut,
        ),
      ],
      children: [
        const SizedBox(
          height: 60,
          child: Align(alignment: Alignment.centerLeft, child: Wordmark(width: 120)),
        ),
        const SizedBox(height: 14),
        _AccountPanel(auth.user),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: CustomPaint(size: const Size.square(30), painter: _GaragePainter(signal.action)),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'No vehicles yet',
                      style: sans(17, weight: FontWeight.w600, height: 1.25, color: signal.ink),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'This version covers signing in. Adding vehicles comes in a later one.',
                    style: sans(15, color: signal.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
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
            Text('Signed in as', style: sans(13, color: signal.muted)),
            const SizedBox(height: 3),
            Text(user.displayName.isEmpty ? user.username : user.displayName, style: reading(30, color: signal.ink)),
            const SizedBox(height: 13),
            _row(signal, 'Username', user.username),
            _row(signal, 'Role', user.isAdministrator ? 'Installation administrator' : 'Owner'),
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
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: sans(15, color: signal.muted)),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: sans(15, weight: FontWeight.w600, color: signal.ink),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _GaragePainter extends CustomPainter {
  const _GaragePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 24)
      ..drawPath(
        Path()
          ..addPolygon(const [Offset(3, 9), Offset(12, 4), Offset(21, 9), Offset(21, 20), Offset(3, 20)], true)
          ..addPolygon(const [Offset(7, 20), Offset(7, 12), Offset(17, 12), Offset(17, 20)], false)
          ..addPolygon(const [Offset(7, 15), Offset(17, 15)], false),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.7
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );
  }

  @override
  bool shouldRepaint(_GaragePainter old) => old.color != color;
}
