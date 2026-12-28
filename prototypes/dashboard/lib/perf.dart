import 'dart:async';
import 'dart:convert';

import 'package:flutter/scheduler.dart';

import 'platform_stub.dart' if (dart.library.js_interop) 'platform_web.dart' as platform;

/// Percentile of an unsorted list, by nearest rank.
double percentile(List<double> values, double p) {
  if (values.isEmpty) return 0;
  final sorted = [...values]..sort();
  return sorted[((sorted.length - 1) * p).round()];
}

/// Rendering results for one interaction.
class Phase {
  Phase(this.name, this.build, this.raster, this.gaps, [this.startedAt = 0]);
  final String name;

  /// Wall-clock start in milliseconds, so a harness can match it to host load.
  final int startedAt;

  /// Milliseconds. [gaps] are the times between browser animation frames.
  final List<double> build, raster, gaps;

  /// The display interval. Slow frames can only raise the gaps, so a low percentile is the safest estimate.
  double get interval => percentile(gaps, .25);
  int get late => gaps.where((g) => g > interval * 1.5).length;
  double get fps => gaps.isEmpty ? 0 : 1000 * gaps.length / gaps.reduce((a, b) => a + b);

  Map<String, Object> toJson() {
    double r(double v) => double.parse(v.toStringAsFixed(2));
    Map<String, Object> stats(List<double> v) => {
      'p50': r(percentile(v, .5)),
      'p90': r(percentile(v, .9)),
      'p99': r(percentile(v, .99)),
      'max': r(percentile(v, 1)),
    };
    return {
      'name': name,
      'startedAt': startedAt,
      'frames': build.length,
      'buildMs': stats(build),
      'rasterMs': stats(raster),
      'gapMs': stats(gaps),
      'browserFrames': gaps.length,
      'lateFrames': late,
      'fps': r(fps),
    };
  }
}

/// Records Flutter frame timings and browser frame gaps around an interaction.
Future<Phase> measure(String name, Future<void> Function() action) async {
  final timings = <FrameTiming>[];
  void collect(List<FrameTiming> t) => timings.addAll(t);
  final scheduler = SchedulerBinding.instance;
  await _flush();
  scheduler.addTimingsCallback(collect);
  final startedAt = DateTime.now().millisecondsSinceEpoch;
  platform.startCadence();
  await action();
  final gaps = (jsonDecode(platform.stopCadence()) as List).map((v) => (v as num).toDouble()).toList();
  await _flush();
  scheduler.removeTimingsCallback(collect);
  double ms(Duration d) => d.inMicroseconds / 1000;
  return Phase(name, [for (final t in timings) ms(t.buildDuration)], [for (final t in timings) ms(t.rasterDuration)], gaps, startedAt);
}

/// Release builds report timings about once a second, when a frame is drawn.
Future<void> _flush() async {
  await Future<void>.delayed(const Duration(milliseconds: 1100));
  SchedulerBinding.instance.scheduleFrame();
  await Future<void>.delayed(const Duration(milliseconds: 150));
}
