import 'package:flutter/widgets.dart';

/// Line icons on a 24 grid, copied from the mockups in docs/design as SVG path data.
enum SignalIcons {
  home('M3.5 10.5L12 4l8.5 6.5V20h-17zM7.5 20v-6h9v6M7.5 17h9'),
  history('M4 12a8 8 0 1 0 2.6-5.9L4 8.5M4 4.5v4h4M12 7.5V12l3 2'),
  add('M12 5v14M5 12h14'),
  care('M14.5 10.5L5 20a1.8 1.8 0 0 1-2.5-2.5L12 8a5 5 0 0 1 6.3-4L15.5 7l.6 2.4 2.4.6 2.8-2.8a5 5 0 0 1-6.8 3.3z'),
  stats('M4 4v16h16M8.5 16v-4M13 16V8M17.5 16v-6'),
  settings('M4 7h9M17 7h3M4 17h3M11 17h9M13 7a2 2 0 1 0 4 0a2 2 0 1 0-4 0M7 17a2 2 0 1 0 4 0a2 2 0 1 0-4 0'),
  down('M6 9.5l6 6 6-6'),
  left('M15 5l-7 7 7 7'),
  right('M9 5l7 7-7 7'),
  check('M5 12.5l4.5 4.5L19 7.5'),
  garage('M3 9l9-5 9 5v11H3zM7 20v-8h10v8M7 15h10'),
  fuel(
    'M5 20V5.5A1.5 1.5 0 0 1 6.5 4h6A1.5 1.5 0 0 1 14 5.5V20M3.5 20h12M7.5 7.5h4v3.5h-4zM14 12h1.5a1.5 1.5 0 0 1 1.5 1.5V16a1.7 1.7 0 0 0 3.4 0V9L17 5.5',
  ),
  charging('M13 3L5.5 13.5H11L10 21l8-11h-5.5z'),
  expense('M6 3.5h9l3.5 3.5v13.5H6zM14.5 3.5V7.5h4M9 11.5h6.5M9 14.5h6.5M9 17.5h3.5'),
  odometer('M3 7.5h18v9H3zM9 7.5v9M15 7.5v9M18 10.5v3'),
  note('M5 4h14v11l-5 5H5zM14 20v-5h5M8.5 8.5h7M8.5 12h4'),
  close('M6 6l12 12M18 6L6 18'),
  outside('M14 4h6v6M20 4l-9 9M18 14v6H4V6h6'),
  up('M6 14.5l6-6 6 6'),
  edit('M4 20l1-4.5L16 4.5l3.5 3.5L8.5 19zM13.5 7l3.5 3.5'),
  archive('M3.5 4.5h17v4h-17zM5 8.5V20h14V8.5M9.5 12.5h5'),
  camera('M3.5 7.5h4L9 5h6l1.5 2.5h4V19h-17zM8.5 13a3.5 3.5 0 1 0 7 0a3.5 3.5 0 1 0-7 0'),
  lock('M5 10.5h14V20H5zM8 10.5V8a4 4 0 0 1 8 0v2.5M12 14.5v2'),
  date('M4 5.5h16V20H4zM4 10h16M8 3.5v4M16 3.5v4'),
  phone('M7 3h10v18H7zM10.5 18h3'),
  screen('M3.5 5h17v11h-17zM9 20h6M12 16v4'),
  clock('M3.5 12a8.5 8.5 0 1 0 17 0a8.5 8.5 0 1 0-17 0M12 7v5l3.5 2'),
  alert('M12 4l9 16H3zM12 10v4.5M12 17v.1'),
  sync('M4.5 11a7.5 7.5 0 0 1 13-4L20 9.5M20 4.5v5h-5M19.5 13a7.5 7.5 0 0 1-13 4L4 14.5M4 19.5v-5h5'),
  load('M12 4v11M7 10.5l5 5 5-5M5 20h14'),
  offline('M4 4l16 16M9 6.5a5.5 5.5 0 0 1 8 4a4 4 0 0 1 2.8 6.3M6.5 9.7a4.2 4.2 0 0 0 .5 8.3h9.5'),
  attach(
    'M19.5 11.5l-7.8 7.8a4.6 4.6 0 0 1-6.5-6.5l8.3-8.3a3.1 3.1 0 0 1 4.4 4.4l-8.2 8.2a1.5 1.5 0 0 1-2.2-2.2l7.3-7.3',
  ),
  pdf('M6 3.5h8.5l4 4v13H6zM14.5 3.5v4h4M9 12h6.5M9 15h6.5M9 18h3.5'),
  image('M4 5h16v14H4zM4 16l4.5-4.5 4 4 2.5-2.5 5 5M14.5 9a1.5 1.5 0 1 0 3 0a1.5 1.5 0 1 0-3 0'),
  save('M12 4v11M7.5 11l4.5 4.5 4.5-4.5M4.5 19.5h15'),
  print('M7 8V3.5h10V8M7 17H4V8.5h16V17h-3M7 14h10v6.5H7zM16.5 11.3v.1'),
  search('M11 4.5a6.5 6.5 0 1 0 0 13a6.5 6.5 0 1 0 0-13M15.8 15.8l4.2 4.2'),
  filter('M4 6h16M7 12h10M10 18h4'),
  pause('M8.5 5v14M15.5 5v14');

  const SignalIcons(this._data);
  final String _data;

  static final _paths = <SignalIcons, Path>{};
  Path get path => _paths[this] ??= parsePath(_data);
}

/// Draws an icon. Its meaning belongs in a label beside it or on the control around it.
class SignalIcon extends StatelessWidget {
  const SignalIcon(this.icon, {super.key, this.size = 22, required this.color});
  final SignalIcons icon;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _IconPainter(icon, color));
}

class _IconPainter extends CustomPainter {
  const _IconPainter(this.icon, this.color);
  final SignalIcons icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas
    ..scale(size.width / 24)
    ..drawPath(
      icon.path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );

  @override
  bool shouldRepaint(_IconPainter old) => old.icon != icon || old.color != color;
}

/// The part of SVG path syntax the drawings use: M, L, H, V, C, A and Z, absolute or relative.
Path parsePath(String data) {
  final path = Path();
  final tokens = RegExp(r'[A-Za-z]|-?\d*\.?\d+').allMatches(data).map((match) => match[0]!).toList();
  final letter = RegExp('[A-Za-z]');
  var at = Offset.zero, start = Offset.zero, command = '', i = 0;
  double number() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (letter.hasMatch(tokens[i])) command = tokens[i++];
    final relative = command == command.toLowerCase();
    final origin = relative ? at : Offset.zero;
    switch (command.toUpperCase()) {
      case 'M':
        start = at = origin + Offset(number(), number());
        path.moveTo(at.dx, at.dy);
        command = relative ? 'l' : 'L'; // Further pairs after a move are lines.
      case 'L':
        at = origin + Offset(number(), number());
        path.lineTo(at.dx, at.dy);
      case 'H':
        at = Offset(origin.dx + number(), at.dy);
        path.lineTo(at.dx, at.dy);
      case 'V':
        at = Offset(at.dx, origin.dy + number());
        path.lineTo(at.dx, at.dy);
      case 'C':
        final first = origin + Offset(number(), number()), second = origin + Offset(number(), number());
        at = origin + Offset(number(), number());
        path.cubicTo(first.dx, first.dy, second.dx, second.dy, at.dx, at.dy);
      case 'A':
        final radius = Radius.elliptical(number(), number());
        final rotation = number(), large = number() == 1, clockwise = number() == 1;
        at = origin + Offset(number(), number());
        path.arcToPoint(at, radius: radius, rotation: rotation, largeArc: large, clockwise: clockwise);
      case 'Z':
        path.close();
        at = start;
      default:
        throw FormatException('Unsupported path command $command', data);
    }
  }
  return path;
}
