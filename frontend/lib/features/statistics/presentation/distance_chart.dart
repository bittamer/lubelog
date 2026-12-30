import 'dart:math' as math;

import 'package:decimal/decimal.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart' show AnalyticsGranularity;
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/period_distance.dart';
import '../domain/stats_period.dart';

/// Custom-painted Signal orange interactive bar chart for period distance buckets.
///
/// Tapping or dragging across the chart inspects any bucket's exact distance and date range.
/// Estimated buckets are cross-hatched; uncovered buckets show a subtle dashed baseline rather than
/// a misleading zero bar.
class DistanceChart extends StatefulWidget {
  const DistanceChart({super.key, required this.granularity, required this.buckets, required this.formats});

  final AnalyticsGranularity granularity;
  final List<DistanceBucket> buckets;
  final Formats formats;

  @override
  State<DistanceChart> createState() => _DistanceChartState();
}

class _DistanceChartState extends State<DistanceChart> {
  int _selected = 0;

  @override
  void initState() {
    super.initState();
    _selected = _defaultSelection(widget.buckets);
  }

  @override
  void didUpdateWidget(covariant DistanceChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.buckets.length != widget.buckets.length ||
        oldWidget.granularity != widget.granularity ||
        (widget.buckets.isNotEmpty &&
            oldWidget.buckets.isNotEmpty &&
            (oldWidget.buckets.first.start != widget.buckets.first.start ||
                oldWidget.buckets.last.end != widget.buckets.last.end))) {
      _selected = _defaultSelection(widget.buckets);
    } else if (_selected >= widget.buckets.length) {
      _selected = _defaultSelection(widget.buckets);
    }
  }

  static int _defaultSelection(List<DistanceBucket> buckets) {
    if (buckets.isEmpty) return 0;
    for (var i = buckets.length - 1; i >= 0; i--) {
      if (buckets[i].distanceKm != null) return i;
    }
    return buckets.length - 1;
  }

  String _granularityLabel(Strings strings) => switch (widget.granularity) {
    AnalyticsGranularity.daily => strings.statsDailyUsage,
    AnalyticsGranularity.weekly => strings.statsWeeklyUsage,
    AnalyticsGranularity.monthly => strings.statsMonthlyUsage,
    AnalyticsGranularity.yearly => strings.statsYearlyUsage,
  };

  String _bucketRangeLabel(DistanceBucket bucket) {
    final lang = widget.formats.language;
    if (widget.granularity == AnalyticsGranularity.monthly &&
        bucket.start.day == 1 &&
        bucket.end.day == CalendarDate.daysInMonth(bucket.end.year, bucket.end.month)) {
      return DateFormat.yMMMM(lang).format(bucket.start.asUtc);
    }
    if (widget.granularity == AnalyticsGranularity.yearly &&
        bucket.start.month == 1 &&
        bucket.start.day == 1 &&
        bucket.end.month == 12 &&
        bucket.end.day == 31) {
      return '${bucket.start.year}';
    }
    if (bucket.start == bucket.end) {
      return widget.formats.date(bucket.start.iso);
    }
    return '${widget.formats.date(bucket.start.iso)} – ${widget.formats.date(bucket.end.iso)}';
  }

  String _shortAxisLabel(DistanceBucket bucket) {
    final lang = widget.formats.language;
    return switch (widget.granularity) {
      AnalyticsGranularity.daily => DateFormat.MMMd(lang).format(bucket.start.asUtc),
      AnalyticsGranularity.weekly => DateFormat.MMMd(lang).format(bucket.start.asUtc),
      AnalyticsGranularity.monthly => DateFormat.MMM(lang).format(bucket.start.asUtc),
      AnalyticsGranularity.yearly => '${bucket.start.year}',
    };
  }

  void _pickAt(double dx, double width) {
    if (widget.buckets.isEmpty || width <= 0) return;
    final index = ((dx / width) * widget.buckets.length).floor().clamp(0, widget.buckets.length - 1);
    if (index != _selected) setState(() => _selected = index);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.buckets.isEmpty) return const SizedBox.shrink();
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final bucket = widget.buckets[_selected];
    final maxKm = _maxDistance(widget.buckets);
    final valueText = switch (bucket.distanceKm) {
      final km? => bucket.minimum ? strings.atLeast(widget.formats.travelled(km)) : widget.formats.travelled(km),
      null => strings.statsNoCoverage,
    };

    final axisIndices = _axisIndices(widget.buckets.length);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: signal.panel,
        borderRadius: Radii.panel,
        border: Border.all(color: signal.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Space.md,
              runSpacing: Space.xs,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_granularityLabel(strings)} · ${_bucketRangeLabel(bucket)}',
                      style: sans(13, color: signal.muted),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      valueText,
                      key: const ValueKey('distance-chart-readout'),
                      style: reading(24, height: 1.15, color: bucket.distanceKm == null ? signal.muted : signal.ink),
                    ),
                  ],
                ),
                if (bucket.estimated)
                  StatusTag(strings.statsEstimatedBoundary, icon: SignalIcons.clock)
                else if (bucket.minimum)
                  StatusTag(strings.statsMinimumGap, icon: SignalIcons.alert, warning: true)
                else
                  Text(strings.statsTapToInspect, style: sans(12, color: signal.muted)),
              ],
            ),
            const SizedBox(height: Space.md),
            LayoutBuilder(
              builder: (context, constraints) {
                final chartWidth = constraints.maxWidth;
                return Semantics(
                  label: '${_granularityLabel(strings)}. ${_bucketRangeLabel(bucket)}: $valueText',
                  child: GestureDetector(
                    key: const ValueKey('distance-chart-canvas'),
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) => _pickAt(details.localPosition.dx, chartWidth),
                    onHorizontalDragUpdate: (details) => _pickAt(details.localPosition.dx, chartWidth),
                    child: SizedBox(
                      height: 136,
                      width: chartWidth,
                      child: CustomPaint(
                        painter: _DistanceBarPainter(
                          buckets: widget.buckets,
                          selected: _selected,
                          maxKm: maxKm,
                          accent: signal.accent,
                          line: signal.line,
                          edge: signal.edge,
                          warn: signal.warn,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: axisIndices.length == widget.buckets.length
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.spaceBetween,
              children: [
                for (final i in axisIndices)
                  if (axisIndices.length == widget.buckets.length)
                    Expanded(
                      child: Text(
                        _shortAxisLabel(widget.buckets[i]),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(12, color: i == _selected ? signal.ink : signal.muted),
                      ),
                    )
                  else
                    Flexible(
                      child: Text(
                        _shortAxisLabel(widget.buckets[i]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(12, color: i == _selected ? signal.ink : signal.muted),
                      ),
                    ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static double _maxDistance(List<DistanceBucket> buckets) {
    var best = 0.0;
    for (final b in buckets) {
      if (b.distanceKm case final Decimal km) {
        final v = km.toDouble();
        if (v > best) best = v;
      }
    }
    return best;
  }

  static List<int> _axisIndices(int count) {
    if (count <= 1) return const [0];
    if (count <= 6) return [for (var i = 0; i < count; i++) i];
    return [0, count ~/ 2, count - 1];
  }
}

class _DistanceBarPainter extends CustomPainter {
  const _DistanceBarPainter({
    required this.buckets,
    required this.selected,
    required this.maxKm,
    required this.accent,
    required this.line,
    required this.edge,
    required this.warn,
  });

  final List<DistanceBucket> buckets;
  final int selected;
  final double maxKm;
  final Color accent;
  final Color line;
  final Color edge;
  final Color warn;

  @override
  void paint(Canvas canvas, Size size) {
    final count = buckets.length;
    if (count == 0 || size.width <= 0 || size.height <= 0) return;

    const topPad = 8.0;
    final baseline = size.height - 1.0;
    final plotHeight = math.max(1.0, baseline - topPad);

    // Subtle reference gridlines + baseline.
    final gridPaint = Paint()
      ..color = line.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    canvas
      ..drawLine(Offset(0, topPad), Offset(size.width, topPad), gridPaint)
      ..drawLine(Offset(0, topPad + plotHeight / 2), Offset(size.width, topPad + plotHeight / 2), gridPaint)
      ..drawLine(
        Offset(0, baseline),
        Offset(size.width, baseline),
        Paint()
          ..color = line
          ..strokeWidth = 1,
      );

    final slot = size.width / count;
    final gap = count > 20 ? 2.0 : (count > 10 ? 4.0 : 6.0);
    final barWidth = math.min(34.0, math.max(2.0, slot - gap));
    final radius = Radius.circular(math.min(5.0, barWidth / 2));

    for (var i = 0; i < count; i++) {
      final bucket = buckets[i];
      final isSelected = i == selected;
      final cx = (i + 0.5) * slot;
      final left = cx - barWidth / 2;
      final right = cx + barWidth / 2;

      if (bucket.distanceKm == null) {
        // Uncovered bucket: subtle dashed mark on baseline (never drawn as zero).
        final dashPaint = Paint()
          ..color = isSelected ? accent : edge
          ..strokeWidth = isSelected ? 2.5 : 1.5;
        canvas.drawLine(Offset(left, baseline - 2), Offset(right, baseline - 2), dashPaint);
        continue;
      }

      final value = bucket.distanceKm!.toDouble();
      final fraction = maxKm > 0 ? (value / maxKm).clamp(0.0, 1.0) : 0.0;
      final barHeight = value == 0 ? 4.0 : math.max(6.0, fraction * plotHeight);
      final rect = Rect.fromLTWH(left, baseline - barHeight, barWidth, barHeight);
      final rrect = RRect.fromRectAndCorners(rect, topLeft: radius, topRight: radius);

      final fillColor = isSelected ? accent : accent.withValues(alpha: 0.36);
      canvas.drawRRect(rrect, Paint()..color = fillColor);

      if (bucket.estimated) {
        // Subtle diagonal hatch marks distinguish estimated boundary buckets.
        canvas.save();
        canvas.clipRRect(rrect);
        final hatchPaint = Paint()
          ..color = (isSelected ? const Color(0xffffffff) : accent).withValues(alpha: isSelected ? 0.32 : 0.45)
          ..strokeWidth = 1.4;
        for (var x = left - barHeight; x < right + barHeight; x += 6) {
          canvas.drawLine(Offset(x, baseline), Offset(x + barHeight, baseline - barHeight), hatchPaint);
        }
        canvas.restore();
      }

      if (bucket.minimum) {
        // Small amber indicator cap when a meter discontinuity occurred in this bucket.
        canvas.drawCircle(Offset(cx, math.max(3.0, rect.top - 4)), 2.5, Paint()..color = warn);
      }
    }
  }

  @override
  bool shouldRepaint(_DistanceBarPainter old) =>
      old.buckets != buckets ||
      old.selected != selected ||
      old.maxKm != maxKm ||
      old.accent != accent ||
      old.line != line ||
      old.edge != edge ||
      old.warn != warn;
}
