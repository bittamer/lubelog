import 'package:material_ui/material_ui.dart';

/// Signal orange tokens from docs/design/odometrix-signal.html and vehicles.html.
@immutable
class Signal extends ThemeExtension<Signal> {
  const Signal._({
    required this.accent,
    required this.action,
    required this.onAction,
    required this.surface,
    required this.panel,
    required this.line,
    required this.ink,
    required this.muted,
    required this.well,
    required this.edge,
    required this.sink,
    required this.tick,
    required this.bad,
    required this.warn,
    required this.nav,
    required this.drumEdge,
    required this.drumFace,
    required this.drumRest,
    required this.body,
    required this.glass,
    required this.badge,
  });

  static const dark = Signal._(
    accent: Color(0xffff7433),
    action: Color(0xffff7433),
    onAction: Color(0xff1c0a02),
    surface: Color(0xff161616),
    panel: Color(0xff212121),
    line: Color(0xff343434),
    ink: Color(0xfff5f4f2),
    muted: Color(0xffaaa8a5),
    well: Color(0xff090909),
    edge: Color(0xff2d2d2d),
    sink: Color(0xff000000),
    tick: Color(0xffcfccc8),
    bad: Color(0xffff7d8e),
    warn: Color(0xffffd25a),
    nav: Color(0xff0f0f0f),
    drumEdge: Color(0xff111111),
    drumFace: Color(0xff3a3a3a),
    drumRest: Color(0xffb0ada9),
    body: Color(0xff5b5957),
    glass: Color(0xff1b1a19),
    badge: Color(0xff2c2a29),
  );

  static const light = Signal._(
    accent: Color(0xffd24e0a),
    action: Color(0xffc04405),
    onAction: Color(0xffffffff),
    surface: Color(0xffeef0f1),
    panel: Color(0xffffffff),
    line: Color(0xffd0d4d7),
    ink: Color(0xff141618),
    muted: Color(0xff565c61),
    well: Color(0xffffffff),
    edge: Color(0xffc6cbce),
    sink: Color(0x1c141618),
    tick: Color(0xff24282b),
    bad: Color(0xffb3152f),
    warn: Color(0xff7d5200),
    nav: Color(0xffffffff),
    drumEdge: Color(0xff000000),
    drumFace: Color(0xff34383b),
    drumRest: Color(0xffa9afb3),
    body: Color(0xff7d858b),
    glass: Color(0xffeef0f1),
    badge: Color(0xffe6e9eb),
  );

  /// Status lamps are the same in both themes.
  static const over = Color(0xffd62843);
  static const onOver = Color(0xffffffff);
  static const soon = Color(0xffffc93c);
  static const onSoon = Color(0xff2a1c00);

  /// Wheels are dark in both themes, so their digits are too bright for any other surface.
  static const drumInk = Color(0xffffffff);

  /// [accent] paints marks. [action] is dark enough for text and for text on top of it.
  final Color accent, action, onAction;
  final Color surface, panel, line, ink, muted;

  /// A recessed instrument face, its rim and its inner shadow.
  final Color well, edge, sink;
  final Color tick;

  /// Text colors for overdue and upcoming work.
  final Color bad, warn;

  /// The navigation bar and rail.
  final Color nav;

  /// An odometer wheel, dark at its edges and lit across the middle, and the zeros in front of a reading.
  final Color drumEdge, drumFace, drumRest;

  /// A vehicle silhouette, its windows, and the small labels beside it.
  final Color body, glass, badge;

  static Signal of(BuildContext context) => Theme.of(context).extension<Signal>()!;

  @override
  Signal copyWith() => this;

  @override
  Signal lerp(Signal? other, double t) => t < 0.5 || other == null ? this : other;
}

/// Distances on a 4-pixel grid.
abstract final class Space {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 24.0;
}

abstract final class Radii {
  static const control = BorderRadius.all(Radius.circular(10));
  static const panel = BorderRadius.all(Radius.circular(12));
  static const well = BorderRadius.all(Radius.circular(16));
}

abstract final class Motion {
  static const sweep = Duration(milliseconds: 600);
  static const sheet = Duration(milliseconds: 200);
  static const sweepCurve = Cubic(.3, .7, .2, 1);

  /// Zero when the person asked for less motion.
  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// Windows at least this wide show the navigation rail instead of the phone bar.
const railBreakpoint = 720.0;

/// Smallest comfortable touch target.
const touchTarget = 48.0;

/// Barlow for the interface.
TextStyle sans(double size, {FontWeight weight = FontWeight.w400, double height = 1.4, Color? color}) => TextStyle(
  fontFamily: 'Barlow',
  fontSize: size,
  fontWeight: weight,
  height: height,
  color: color,
  leadingDistribution: TextLeadingDistribution.even,
);

/// Barlow Condensed for readings and names on instruments. Digits share one width, so a changing
/// value does not shift its neighbours.
TextStyle reading(double size, {double height = 1.1, Color? color}) => TextStyle(
  fontFamily: 'Barlow Condensed',
  fontSize: size,
  fontWeight: FontWeight.w600,
  fontFeatures: const [FontFeature.tabularFigures()],
  height: height,
  color: color,
  leadingDistribution: TextLeadingDistribution.even,
);

ThemeData signalTheme(Brightness brightness) {
  final signal = brightness == Brightness.dark ? Signal.dark : Signal.light;
  return ThemeData(
    brightness: brightness,
    fontFamily: 'Barlow',
    scaffoldBackgroundColor: signal.surface,
    splashFactory: NoSplash.splashFactory,
    colorScheme: ColorScheme.fromSeed(
      seedColor: signal.accent,
      brightness: brightness,
      primary: signal.action,
      onPrimary: signal.onAction,
      surface: signal.surface,
      onSurface: signal.ink,
      error: signal.bad,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: signal.panel,
      surfaceTintColor: const Color(0x00000000),
      headerForegroundColor: signal.ink,
      headerHeadlineStyle: reading(34),
      dividerColor: signal.line,
      weekdayStyle: sans(14, color: signal.muted),
      dayStyle: sans(15),
      yearStyle: sans(15),
      shape: RoundedRectangleBorder(
        borderRadius: Radii.well,
        side: BorderSide(color: signal.line),
      ),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: signal.panel,
      dialBackgroundColor: signal.surface,
      hourMinuteTextStyle: reading(48),
      dayPeriodTextStyle: sans(15, weight: FontWeight.w600),
      helpTextStyle: sans(14, color: signal.muted),
      shape: RoundedRectangleBorder(
        borderRadius: Radii.well,
        side: BorderSide(color: signal.line),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: signal.panel,
      contentTextStyle: sans(15, weight: FontWeight.w500, color: signal.ink),
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.md),
      shape: RoundedRectangleBorder(
        borderRadius: Radii.panel,
        side: BorderSide(color: signal.muted),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: signal.action,
      selectionHandleColor: signal.action,
      selectionColor: signal.action.withValues(alpha: .35),
    ),
    extensions: [signal],
  );
}
