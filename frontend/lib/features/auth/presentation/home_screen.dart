import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/appearance.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/wordmark.dart';
import '../../../core/api/api_failure.dart';
import '../../garage/presentation/personal_garage_panel.dart';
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
        PersonalGaragePanel(accountId: auth.user.id),
        const SizedBox(height: 14),
        FactPanel(
          label: 'Signed in as',
          title: auth.user.displayName.isEmpty ? auth.user.username : auth.user.displayName,
          facts: {'Username': auth.user.username, if (auth.user.isAdministrator) 'Role': 'Installation administrator'},
        ),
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
                    'This version covers signing in and your garage. Adding vehicles comes in a later one.',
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
