import 'package:flutter/widgets.dart';

import 'art.dart';

/// Signal orange tokens, copied from docs/design/odometrix-signal.html.
class Signal {
  const Signal._({
    required this.dark,
    required this.accent,
    required this.action,
    required this.onAccent,
    required this.surface,
    required this.panel,
    required this.nav,
    required this.line,
    required this.ink1,
    required this.muted,
    required this.well,
    required this.edge,
    required this.sink,
    required this.sinkBlur,
    required this.wellInk,
    required this.tick,
    required this.track,
    required this.drumEdge,
    required this.drumMid,
    required this.drumZero,
    required this.vehicles,
    required this.categories,
    required this.onCategories,
    required this.bad,
    required this.warn,
    required this.art,
  });

  final bool dark;
  final Color accent, action, onAccent, surface, panel, nav, line, ink1, muted;
  final Color well, edge, sink, wellInk, tick, track, drumEdge, drumMid, drumZero;
  final double sinkBlur;
  final List<Color> vehicles, categories, onCategories;
  final Color bad, warn;
  final Map<Ink, Color> art;

  /// Status fills are the same in both themes.
  static const over = Color(0xffd62843);
  static const soon = Color(0xffffc93c);
  static const onSoon = Color(0xff2a1c00);

  static const darkTheme = Signal._(
    dark: true,
    accent: Color(0xffff7433),
    action: Color(0xffff7433),
    onAccent: Color(0xff1c0a02),
    surface: Color(0xff161616),
    panel: Color(0xff212121),
    nav: Color(0xff0f0f0f),
    line: Color(0xff343434),
    ink1: Color(0xfff5f4f2),
    muted: Color(0xffaaa8a5),
    well: Color(0xff090909),
    edge: Color(0xff2d2d2d),
    sink: Color(0xff000000),
    sinkBlur: 8,
    wellInk: Color(0xffffffff),
    tick: Color(0xffcfccc8),
    track: Color(0xff4a4846),
    drumEdge: Color(0xff111111),
    drumMid: Color(0xff3a3a3a),
    drumZero: Color(0xffb0ada9),
    vehicles: [Color(0xff4a78d8), Color(0xffe8622a), Color(0xff18a89a)],
    categories: [Color(0xffd6d3cf), Color(0xff8b8885), Color(0xff55524f)],
    onCategories: [Color(0xff161616), Color(0xff111111), Color(0xffffffff)],
    bad: Color(0xffff7d8e),
    warn: Color(0xffffd25a),
    art: {
      Ink.b1: Color(0xffaeb4ba),
      Ink.b2: Color(0xff7b828a),
      Ink.gl: Color(0xff14171a),
      Ink.ln: Color(0x00000000),
      Ink.ty: Color(0xff3b4147),
      Ink.rim: Color(0xffd3d7da),
      Ink.lt: Color(0xfffff0c0),
      Ink.mt: Color(0xff666d75),
      Ink.ch: Color(0xffa4abb2),
    },
  );

  static const lightTheme = Signal._(
    dark: false,
    accent: Color(0xffd24e0a),
    action: Color(0xffc04405),
    onAccent: Color(0xffffffff),
    surface: Color(0xffeef0f1),
    panel: Color(0xffffffff),
    nav: Color(0xffffffff),
    line: Color(0xffd0d4d7),
    ink1: Color(0xff141618),
    muted: Color(0xff565c61),
    well: Color(0xffffffff),
    edge: Color(0xffc6cbce),
    sink: Color(0x1c141618),
    sinkBlur: 7,
    wellInk: Color(0xff141618),
    tick: Color(0xff24282b),
    track: Color(0xffc3c8cb),
    drumEdge: Color(0xff000000),
    drumMid: Color(0xff34383b),
    drumZero: Color(0xffa9afb3),
    vehicles: [Color(0xff1a5fb4), Color(0xffd24e0a), Color(0xff0c9382)],
    categories: [Color(0xff2d3236), Color(0xff697075), Color(0xffb4babe)],
    onCategories: [Color(0xffffffff), Color(0xffffffff), Color(0xff141618)],
    bad: Color(0xffb3152f),
    warn: Color(0xff7d5200),
    art: {
      Ink.b1: Color(0xfff7f8f9),
      Ink.b2: Color(0xffcfd4d8),
      Ink.gl: Color(0xff37414a),
      Ink.ln: Color(0xff4d565e),
      Ink.ty: Color(0xff22282d),
      Ink.rim: Color(0xffaeb6bc),
      Ink.lt: Color(0xffffd76a),
      Ink.mt: Color(0xff8d979f),
      Ink.ch: Color(0xff5d666e),
    },
  );

  Color ink(Ink i, Color current) => switch (i) {
    Ink.current => current,
    Ink.accent => accent,
    _ => art[i]!,
  };

  static Signal of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SignalTheme>()!.signal;
}

class SignalTheme extends InheritedWidget {
  const SignalTheme({super.key, required this.signal, required super.child});
  final Signal signal;

  @override
  bool updateShouldNotify(SignalTheme old) => old.signal != signal;
}

const tabular = [FontFeature.tabularFigures()];

/// Barlow for text. Leading is split evenly so line boxes match CSS.
TextStyle sans(double size, {FontWeight weight = FontWeight.w400, double height = 1.4, Color? color}) => TextStyle(
  fontFamily: 'Barlow',
  fontSize: size,
  fontWeight: weight,
  height: height,
  color: color,
  leadingDistribution: TextLeadingDistribution.even,
);

/// Barlow Condensed for readings.
TextStyle reading(double size, {double height = 1.2, Color? color, bool columns = false}) => TextStyle(
  fontFamily: 'Barlow Condensed',
  fontSize: size,
  fontWeight: FontWeight.w600,
  height: height,
  color: color,
  leadingDistribution: TextLeadingDistribution.even,
  fontFeatures: columns ? tabular : null,
);
