import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'art.dart';
import 'art_data.g.dart';
import 'controls.dart';
import 'dashboard.dart';
import 'fixtures.dart';
import 'format.dart';
import 'perf.dart';
import 'platform_stub.dart' if (dart.library.js_interop) 'platform_web.dart' as platform;
import 'state.dart';
import 'tokens.dart';

class PrototypeApp extends StatelessWidget {
  const PrototypeApp(this.state, {super.key});
  final ProtoState state;

  @override
  Widget build(BuildContext context) => WidgetsApp(
    title: 'Dashboard prototype',
    color: Signal.darkTheme.accent,
    debugShowCheckedModeBanner: false,
    pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(settings: settings, pageBuilder: (context, _, _) => builder(context)),
    builder: (context, child) => ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final media = MediaQuery.of(context);
        final dark = switch (state.mode) {
          Mode.system => media.platformBrightness == Brightness.dark,
          Mode.light => false,
          Mode.dark => true,
        };
        final signal = dark ? Signal.darkTheme : Signal.lightTheme;
        platform.setThemeColor(signal.surface.toARGB32());
        return SignalTheme(
          signal: signal,
          child: MediaQuery(
            data: media.copyWith(disableAnimations: media.disableAnimations || state.reduceMotion),
            child: DefaultTextStyle(
              style: sans(15, color: signal.ink1),
              child: child!,
            ),
          ),
        );
      },
    ),
    home: Shell(state),
  );
}

class Shell extends StatefulWidget {
  const Shell(this.state, {super.key});
  final ProtoState state;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  ProtoState get state => widget.state;

  final _scrolls = <String, ScrollController>{};
  List<Phase>? _results;
  bool _measuring = false;

  @override
  void initState() {
    super.initState();
    if (platform.launchOptions()['check'] == '1') {
      Timer(const Duration(seconds: 2), _measure);
    }
  }

  @override
  void dispose() {
    for (final c in _scrolls.values) {
      c.dispose();
    }
    super.dispose();
  }

  String get _key => '${state.data.name}/${state.vehicle}';
  ScrollController get _scroll => _scrolls.putIfAbsent(_key, () => ScrollController(keepScrollOffset: false));

  Duration _motion(int ms) => MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: ms);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      final t = Signal.of(context);
      final media = MediaQuery.of(context);
      final rail = media.size.width >= 720;
      final content = KeyedSubtree(key: ValueKey('${state.place.name}/$_key'), child: _page());
      final page = MediaQuery.disableAnimationsOf(context)
          ? content
          : AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
              child: content,
            );
      return PopScope(
        canPop: state.atRoot,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) state.back();
        },
        child: ColoredBox(
          color: t.surface,
          child: rail
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _nav(rail: true),
                    Expanded(child: SafeArea(left: false, child: page)),
                  ],
                )
              : Column(
                  children: [
                    Expanded(child: SafeArea(bottom: false, child: page)),
                    _nav(),
                  ],
                ),
        ),
      );
    },
  );

  Widget _page() {
    if (state.place != Place.home) {
      final name = _places[state.place]!.$1;
      return _Message(
        header: _header(),
        title: '$name isn’t in this prototype',
        body: 'M0 covers the Home dashboard only. $name is reviewed and built in a later milestone.',
        action: 'Back to Home',
        onAction: () => state.setPlace(Place.home),
      );
    }
    if (state.data == Data.failed) {
      return _Message(
        header: _header(),
        title: 'Couldn’t open this garage',
        body: 'The dashboard data didn’t load, so no totals are shown. Nothing was changed.',
        action: 'Try again',
        onAction: () => state.setData(Data.full),
      );
    }
    return Dashboard(
      garage: state.garage,
      vehicle: state.vehicle,
      month: state.month,
      onMonth: state.setMonth,
      onVehicle: state.setVehicle,
      onCare: () => state.setPlace(Place.care),
      header: _header(),
      controller: _scroll,
    );
  }

  Widget _header() {
    final t = Signal.of(context);
    final v = state.vehicle;
    final failed = state.data == Data.failed;
    final width = MediaQuery.sizeOf(context).width;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
      child: Row(
        children: [
          ArtView(wordmark, width: width < 340 ? 84 : 108, label: 'Odometrix'),
          const SizedBox(width: 6),
          Expanded(
            child: failed
                ? const SizedBox(height: 44)
                : Align(
                    alignment: Alignment.centerRight,
                    child: Press(
                      onTap: _openVehicles,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            if (v == null && width >= 300) ArtView(iconGarage, width: 17),
                            Flexible(
                              child: Text(
                                switch (v) {
                                  null => 'All vehicles',
                                  _ when width < 340 => state.garage.vehicles[v].name,
                                  _ => state.garage.vehicles[v].fullName,
                                },
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: sans(15, weight: FontWeight.w600),
                              ),
                            ),
                            ArtView(iconDown, width: 17),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          Press(
            onTap: _openSettings,
            label: 'Prototype settings',
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(child: ArtView(iconGear, width: 22, color: t.muted)),
            ),
          ),
        ],
      ),
    );
  }

  static final _places = {
    Place.home: ('Home', iconHome),
    Place.history: ('History', iconHistory),
    Place.care: ('Care', iconCare),
    Place.stats: ('Stats', iconStats),
  };

  Widget _nav({bool rail = false}) {
    final t = Signal.of(context);
    final inset = MediaQuery.paddingOf(context);
    Widget item(Place p) {
      final (name, icon) = _places[p]!;
      final on = state.place == p;
      return Press(
        onTap: () => state.setPlace(p),
        selected: on,
        label: name,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: rail ? 9 : 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              ArtView(icon, width: 22, color: on ? t.action : t.muted),
              Text(
                name,
                style: sans(12, weight: FontWeight.w500, color: on ? t.ink1 : t.muted),
              ),
            ],
          ),
        ),
      );
    }

    final add = Press(
      onTap: _openAdd,
      label: 'Add',
      radius: 29,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: t.accent,
              border: Border.all(color: t.nav, width: 4),
            ),
            child: ArtView(iconAdd, width: 22, color: t.onAccent),
          ),
          Transform.translate(
            offset: Offset(0, rail ? 0 : -4),
            child: Text(
              'Add',
              style: sans(12, weight: FontWeight.w500, color: t.ink1),
            ),
          ),
        ],
      ),
    );

    // Tab labels stay within the bar. Large text is honoured everywhere else.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: rail
          ? Container(
              width: 84 + inset.left,
              padding: EdgeInsets.only(left: inset.left, top: 8 + inset.top),
              decoration: BoxDecoration(
                color: t.nav,
                border: Border(right: BorderSide(color: t.line)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [item(Place.home), item(Place.history), item(Place.care), item(Place.stats), const SizedBox(height: 8), add],
                ),
              ),
            )
          : Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: EdgeInsets.fromLTRB(8, 7, 8, math.max(14, inset.bottom)),
                  decoration: BoxDecoration(
                    color: t.nav,
                    border: Border(top: BorderSide(color: t.line)),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: item(Place.home)),
                      Expanded(child: item(Place.history)),
                      const Expanded(child: SizedBox()),
                      Expanded(child: item(Place.care)),
                      Expanded(child: item(Place.stats)),
                    ],
                  ),
                ),
                Positioned(
                  top: -16,
                  left: 0,
                  right: 0,
                  child: Center(child: SizedBox(width: 64, child: add)),
                ),
              ],
            ),
    );
  }

  Future<void> _sheet(String title, List<Widget> Function(BuildContext) children) => Navigator.of(context).push(
    _SheetRoute(
      title: title,
      duration: _motion(200),
      builder: (context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children(context)),
      ),
    ),
  );

  Future<void> _openVehicles() => _sheet(state.garage.name, (context) {
    final t = Signal.of(context);
    final vehicles = state.garage.vehicles;
    void go(int? v) {
      Navigator.pop(context);
      if (v != state.vehicle) state.setVehicle(v);
    }

    Widget check(bool on) => on ? ArtView(iconCheck, width: 22, color: t.action) : const SizedBox(width: 22);
    return [
      if (vehicles.length > 1)
        _SheetRow(
          onTap: () => go(null),
          selected: state.vehicle == null,
          leading: ArtView(iconGarage, width: 22, color: t.action),
          title: 'All vehicles',
          detail: '${vehicles.length} vehicles',
          trailing: check(state.vehicle == null),
        ),
      for (final (i, v) in vehicles.indexed)
        _SheetRow(
          onTap: () => go(i),
          selected: state.vehicle == i,
          leading: ArtView(v.art, width: 68),
          title: v.fullName,
          detail: [
            if (v.odometer != null) '${number(v.odometer!)} km',
            if (v.overdue != null) '1 overdue' else if (v.work.any((w) => w.status == Due.soon)) '1 due soon' else 'nothing due soon',
          ].join(', '),
          trailing: check(state.vehicle == i),
        ),
    ];
  });

  Future<void> _openAdd() => _sheet('Add', (context) {
    final t = Signal.of(context);
    return [
      for (final (icon, name) in [
        (iconFuel, 'Fuel'),
        (iconCare, 'Maintenance'),
        (iconTax, 'Expense'),
        (iconStats, 'Odometer reading'),
        (iconHistory, 'Note'),
      ])
        _SheetRow(
          leading: ArtView(icon, width: 22, color: t.muted),
          title: name,
        ),
      const Padding(padding: EdgeInsets.only(top: 8), child: Muted('Saving entries isn’t part of this prototype.')),
    ];
  });

  Future<void> _openSettings() => _sheet('Prototype settings', (context) {
    final load = jsonDecode(platform.loadReport()) as Map<String, dynamic>;
    return [
      const SizedBox(height: 4),
      Segments(
        label: 'Theme',
        value: state.mode,
        options: const {Mode.system: 'System', Mode.light: 'Light', Mode.dark: 'Dark'},
        onChanged: state.setMode,
      ),
      const SizedBox(height: 12),
      Segments(
        label: 'Motion',
        value: state.reduceMotion,
        options: const {false: 'System', true: 'Reduced'},
        onChanged: state.setReduceMotion,
      ),
      const SizedBox(height: 12),
      Segments(
        label: 'Synthetic data',
        value: state.data,
        options: const {Data.full: '3 vehicles', Data.sparse: '2 services', Data.failed: 'Load error'},
        onChanged: (v) {
          state.setData(v);
          Navigator.pop(context);
        },
      ),
      const SizedBox(height: 12),
      _SheetRow(
        onTap: _measuring
            ? null
            : () {
                Navigator.pop(context);
                _measure();
              },
        leading: ArtView(iconStats, width: 22, color: Signal.of(context).action),
        title: 'Measure this device',
        detail: 'Runs scrolling and transitions for about 35 seconds',
      ),
      if (load.isNotEmpty)
        Muted('Loaded in ${load['visibleMs']} ms · ${load['launch']} · ${load['renderer']} · ${load['source']} · ${load['transferKB']} KB'),
      if (_results != null)
        for (final p in _results!)
          Muted(
            '${p.name}: ${p.fps.toStringAsFixed(0)} fps, ${p.late} of ${p.gaps.length} late, build p90 ${percentile(p.build, .9).toStringAsFixed(1)} ms',
          ),
    ];
  });

  /// Drives the real UI and records each interaction. Results go to the
  /// settings sheet and to the local server that served the page.
  Future<void> _measure() async {
    if (_measuring) return;
    _measuring = true;
    final before = (state.mode, state.vehicle);
    Future<void> pause(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
    state.setData(Data.full);
    await pause(400);

    Future<void> scroll() async {
      final c = _scroll;
      for (var i = 0; i < 2; i++) {
        await c.animateTo(c.position.maxScrollExtent, duration: const Duration(milliseconds: 1400), curve: Curves.easeInOut);
        await c.animateTo(0, duration: const Duration(milliseconds: 1000), curve: Curves.easeInOut);
      }
    }

    final phases = [
      await measure('Scroll overview', scroll),
      await measure('Switch vehicle', () async {
        for (final v in [1, 0, 2, null, 1, null, 1]) {
          state.setVehicle(v);
          await pause(400);
        }
      }),
      await measure('Scroll vehicle', scroll),
      await measure('Change month', () async {
        for (final m in [4, 3, 2, 1, 0, 5]) {
          state.setMonth(m);
          await pause(300);
        }
      }),
      await measure('Open sheet', () async {
        for (var i = 0; i < 3; i++) {
          unawaited(_openVehicles());
          await pause(400);
          if (mounted) Navigator.of(context).pop();
          await pause(400);
        }
      }),
      await measure('Change theme', () async {
        for (final m in [Mode.light, Mode.dark, Mode.light, Mode.dark]) {
          state.setMode(m);
          await pause(300);
        }
      }),
    ];
    state.setMode(before.$1);
    state.setVehicle(before.$2);
    _measuring = false;
    if (!mounted) return;
    final size = MediaQuery.sizeOf(context);
    platform.publish(
      'rendering',
      jsonEncode({
        'viewport': '${size.width.round()}x${size.height.round()}',
        'dpr': MediaQuery.devicePixelRatioOf(context),
        'reducedMotion': MediaQuery.disableAnimationsOf(context),
        'phases': phases,
      }),
    );
    setState(() => _results = phases);
    unawaited(_openSettings());
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.header, required this.title, required this.body, required this.action, required this.onAction});
  final Widget header;
  final String title, body, action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    return SingleChildScrollView(
      child: Center(
        child: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 72, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: sans(20, weight: FontWeight.w600, height: 1.25)),
                    const SizedBox(height: 6),
                    Text(body, style: sans(15, color: t.muted)),
                    const SizedBox(height: 18),
                    Press(
                      onTap: onAction,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 46),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        // White on the light accent is 4.3:1. The action colour passes for text.
                        decoration: BoxDecoration(color: t.action, borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          action,
                          style: sans(15, weight: FontWeight.w600, color: t.onAccent),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({this.onTap, this.selected, required this.leading, required this.title, this.detail, this.trailing});
  final VoidCallback? onTap;
  final bool? selected;
  final Widget leading;
  final String title;
  final String? detail;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    final row = Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Row(
        spacing: 12,
        children: [
          SizedBox(width: 68, child: Center(child: leading)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: sans(15, weight: FontWeight.w600)),
                if (detail != null) Muted(detail!),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
    return onTap == null ? row : Press(onTap: onTap!, selected: selected, child: row);
  }
}

/// Bottom sheet. Closes on the scrim, Escape and browser Back.
class _SheetRoute extends PopupRoute<void> {
  _SheetRoute({required this.title, required this.duration, required this.builder});
  final String title;
  final Duration duration;
  final WidgetBuilder builder;

  @override
  Color get barrierColor => const Color(0x88000000);
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => 'Close';
  @override
  Duration get transitionDuration => duration;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondary) {
    final t = Signal.of(context);
    final media = MediaQuery.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
        child: Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          namesRoute: true,
          label: title,
          child: Container(
            constraints: BoxConstraints(maxWidth: 520, maxHeight: media.size.height * .9),
            decoration: BoxDecoration(
              color: t.panel,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, math.max(20, media.padding.bottom)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(title, style: sans(16, weight: FontWeight.w600, height: 1.25)),
                  ),
                  const SizedBox(height: 8),
                  builder(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
