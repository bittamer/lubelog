import 'package:decimal/decimal.dart';
import 'package:rational/rational.dart';

import '../../../core/api/generated/odometrix_api.dart' show AnalyticsGranularity, DistanceProblem;
import '../../history/domain/vehicle_distance.dart';
import 'stats_period.dart';

final _exactFactor = BigInt.from(10).pow(7);

Decimal _rationalToDecimal(Rational value) {
  if (value <= Rational.zero) return Decimal.zero;
  final num = value.numerator;
  final den = value.denominator;
  final scaled = (num * _exactFactor * BigInt.two + den) ~/ (den * BigInt.two);
  return Decimal.fromBigInt(scaled).shift(-7);
}

/// One vehicle's ownership bounds and readings for period distance calculations.
class VehicleInput {
  const VehicleInput({
    required this.id,
    required this.observations,
    this.name = '',
    this.purchasedAt,
    this.soldAt,
    this.archivedAt,
  });

  final String id;
  final String name;
  final List<Observation> observations;
  final CalendarDate? purchasedAt;
  final CalendarDate? soldAt;
  final DateTime? archivedAt;

  bool get isArchived => archivedAt != null;
}

class _Segment {
  const _Segment({
    required this.startMs,
    required this.endMs,
    required this.distance,
    required this.startId,
    required this.endId,
  });

  final int startMs;
  final int endMs;
  final Rational distance;
  final String startId;
  final String endId;
}

class _Gap {
  const _Gap({required this.startMs, required this.endMs, required this.problem});

  final int startMs;
  final int endMs;
  final DistanceProblem problem;
}

class _WindowEval {
  const _WindowEval({
    required this.distance,
    required this.estimated,
    required this.hasDiscontinuity,
    required this.coveredStartMs,
    required this.coveredEndMs,
    required this.coveredEndAtBound,
    required this.boundaryReadingIds,
  });

  static const empty = _WindowEval(
    distance: null,
    estimated: false,
    hasDiscontinuity: false,
    coveredStartMs: null,
    coveredEndMs: null,
    coveredEndAtBound: false,
    boundaryReadingIds: {},
  );

  final Rational? distance;
  final bool estimated;
  final bool hasDiscontinuity;
  final int? coveredStartMs;
  final int? coveredEndMs;
  final bool coveredEndAtBound;
  final Set<String> boundaryReadingIds;

  bool get minimum => distance != null && hasDiscontinuity;
}

class _PreparedVehicle {
  const _PreparedVehicle({
    required this.vehicle,
    required this.measured,
    required this.segments,
    required this.gaps,
    required this.ownerStartMs,
    required this.ownerEndMs,
    required this.ownerEndInclusive,
  });

  final VehicleInput vehicle;
  final List<Measured> measured;
  final List<_Segment> segments;
  final List<_Gap> gaps;
  final int? ownerStartMs;
  final int? ownerEndMs;
  final bool ownerEndInclusive;
}

_PreparedVehicle _prepareVehicle(VehicleInput vehicle, PeriodCalendar calendar) {
  final vd = VehicleDistance.measure(vehicle.observations);
  final counted = [
    for (final row in vd.readings)
      if (row.distance != null) row,
  ];
  final segments = <_Segment>[];
  final gaps = <_Gap>[];
  for (var i = 1; i < counted.length; i++) {
    final prev = counted[i - 1];
    final curr = counted[i];
    final s0 = prev.reading.at.millisecondsSinceEpoch;
    final s1 = curr.reading.at.millisecondsSinceEpoch;
    if (curr.trip case final trip?) {
      segments.add(
        _Segment(startMs: s0, endMs: s1, distance: trip.toRational(), startId: prev.reading.id, endId: curr.reading.id),
      );
    } else {
      gaps.add(_Gap(startMs: s0, endMs: s1, problem: curr.problem));
    }
  }

  final ownerStartMs = vehicle.purchasedAt == null ? null : calendar.dayStartMs(vehicle.purchasedAt!);
  final int? ownerEndMs;
  final bool ownerEndInclusive;
  if (vehicle.soldAt case final soldAt?) {
    ownerEndMs = calendar.dayStartMs(soldAt.addDays(1));
    ownerEndInclusive = false;
  } else if (vehicle.archivedAt case final archivedAt?) {
    ownerEndMs = archivedAt.millisecondsSinceEpoch;
    ownerEndInclusive = true;
  } else {
    ownerEndMs = null;
    ownerEndInclusive = false;
  }

  return _PreparedVehicle(
    vehicle: vehicle,
    measured: vd.readings,
    segments: segments,
    gaps: gaps,
    ownerStartMs: ownerStartMs,
    ownerEndMs: ownerEndMs,
    ownerEndInclusive: ownerEndInclusive,
  );
}

(int, int, bool)? _clipBounds(_PreparedVehicle prepared, int windowStartMs, int windowEndMs) {
  var effStart = windowStartMs;
  if (prepared.ownerStartMs case final oStart? when oStart > effStart) {
    effStart = oStart;
  }
  var effEnd = windowEndMs;
  var endInclusive = false;
  if (prepared.ownerEndMs case final oEnd? when oEnd <= effEnd) {
    if (oEnd < effEnd) {
      effEnd = oEnd;
      endInclusive = prepared.ownerEndInclusive;
    } else {
      endInclusive = false;
    }
  }
  if (effStart > effEnd || (effStart == effEnd && !endInclusive)) return null;
  return (effStart, effEnd, endInclusive);
}

_WindowEval _evaluateWindow(_PreparedVehicle prepared, int windowStartMs, int windowEndMs) {
  final bounds = _clipBounds(prepared, windowStartMs, windowEndMs);
  if (bounds == null) return _WindowEval.empty;
  final (effStart, effEnd, endInclusive) = bounds;

  var hasCoverage = false;
  var total = Rational.zero;
  var estimated = false;
  int? covStart;
  int? covEnd;
  final boundaryIds = <String>{};

  for (final seg in prepared.segments) {
    if (seg.startMs == seg.endMs) {
      final inBounds = endInclusive
          ? effStart <= seg.startMs && seg.startMs <= effEnd
          : effStart <= seg.startMs && seg.startMs < effEnd;
      if (inBounds) {
        hasCoverage = true;
        total += seg.distance;
        covStart = covStart == null || seg.startMs < covStart ? seg.startMs : covStart;
        covEnd = covEnd == null || seg.endMs > covEnd ? seg.endMs : covEnd;
      }
      continue;
    }

    final ov0 = seg.startMs > effStart ? seg.startMs : effStart;
    final ov1 = seg.endMs < effEnd ? seg.endMs : effEnd;
    if (ov0 < ov1) {
      hasCoverage = true;
      if (ov0 == seg.startMs && ov1 == seg.endMs) {
        total += seg.distance;
      } else {
        total += seg.distance * Rational(BigInt.from(ov1 - ov0), BigInt.from(seg.endMs - seg.startMs));
        if (seg.distance > Rational.zero) estimated = true;
        if (ov0 > seg.startMs) boundaryIds.add(seg.startId);
        if (ov1 < seg.endMs) boundaryIds.add(seg.endId);
      }
      covStart = covStart == null || ov0 < covStart ? ov0 : covStart;
      covEnd = covEnd == null || ov1 > covEnd ? ov1 : covEnd;
    }
  }

  var hasDiscontinuity = false;
  for (final gap in prepared.gaps) {
    if (gap.startMs < gap.endMs) {
      if (gap.startMs < effEnd && gap.endMs > effStart) hasDiscontinuity = true;
    } else if (endInclusive
        ? effStart <= gap.startMs && gap.startMs <= effEnd
        : effStart <= gap.startMs && gap.startMs < effEnd) {
      hasDiscontinuity = true;
    }
  }

  if (!hasCoverage) {
    return _WindowEval(
      distance: null,
      estimated: false,
      hasDiscontinuity: hasDiscontinuity,
      coveredStartMs: null,
      coveredEndMs: null,
      coveredEndAtBound: false,
      boundaryReadingIds: const {},
    );
  }

  final endAtBound = covEnd == effEnd && covStart != covEnd;
  return _WindowEval(
    distance: total,
    estimated: estimated,
    hasDiscontinuity: hasDiscontinuity,
    coveredStartMs: covStart,
    coveredEndMs: covEnd,
    coveredEndAtBound: endAtBound,
    boundaryReadingIds: boundaryIds,
  );
}

(CalendarDate?, CalendarDate?) _coveredDates(_WindowEval evaluation, PeriodCalendar calendar) {
  final startMs = evaluation.coveredStartMs;
  final endMsRaw = evaluation.coveredEndMs;
  if (startMs == null || endMsRaw == null) return (null, null);
  final startDate = calendar.dateOfMs(startMs);
  final endDateRaw = calendar.dateOfMs(evaluation.coveredEndAtBound ? endMsRaw - 1 : endMsRaw);
  final endDate = endDateRaw < startDate ? startDate : endDateRaw;
  return (startDate, endDate);
}

/// One adaptive time bucket in the Stats usage chart.
class DistanceBucket {
  const DistanceBucket({
    required this.start,
    required this.end,
    required this.distanceKm,
    required this.estimated,
    required this.minimum,
    required this.hasDiscontinuity,
  });

  final CalendarDate start;
  final CalendarDate end;
  final Decimal? distanceKm;
  final bool estimated;
  final bool minimum;
  final bool hasDiscontinuity;
}

/// Period distance summary for one vehicle.
class VehiclePeriodDistance {
  const VehiclePeriodDistance({
    required this.vehicleId,
    required this.name,
    required this.archived,
    this.coversWindow = false,
    required this.distanceKm,
    required this.estimated,
    required this.minimum,
    required this.hasDiscontinuity,
    required this.coveredStart,
    required this.coveredEnd,
    this.coveredStartMs,
    this.coveredEndMs,
  });

  final String vehicleId;
  final String name;
  final bool archived;

  /// Exact ownership-clipped boundaries. Calendar dates alone hide missing hours.
  /// A vehicle outside ownership contributes neither distance nor spending.
  final bool coversWindow;
  final Decimal? distanceKm;
  final bool estimated;
  final bool minimum;
  final bool hasDiscontinuity;
  final CalendarDate? coveredStart;
  final CalendarDate? coveredEnd;
  final int? coveredStartMs, coveredEndMs;
}

/// One reading contributing to or flanking the inspected period.
class PeriodReading {
  const PeriodReading({required this.vehicleId, required this.measured, required this.boundary});

  final String vehicleId;
  final Measured measured;

  /// True when the reading sits outside the period and anchors boundary interpolation.
  final bool boundary;
}

/// Complete period distance analytics result.
///
/// Mirrors backend/apps/analytics/distance.py. Both must agree with
/// fixtures/calculations/period_distance.json.
class PeriodDistance {
  const PeriodDistance({
    required this.start,
    required this.end,
    required this.granularity,
    required this.distanceKm,
    required this.estimated,
    required this.minimum,
    required this.hasDiscontinuity,
    required this.coveredStart,
    required this.coveredEnd,
    required this.buckets,
    required this.vehicles,
    required this.readings,
  });

  final CalendarDate? start;
  final CalendarDate? end;
  final AnalyticsGranularity granularity;
  final Decimal? distanceKm;
  final bool estimated;
  final bool minimum;
  final bool hasDiscontinuity;
  final CalendarDate? coveredStart;
  final CalendarDate? coveredEnd;
  final List<DistanceBucket> buckets;
  final List<VehiclePeriodDistance> vehicles;
  final List<PeriodReading> readings;
}

DateSpan? _allTimeSpan(List<_PreparedVehicle> preparedList, PeriodCalendar calendar) {
  CalendarDate? minDate;
  CalendarDate? maxDate;

  void record(CalendarDate d) {
    if (minDate == null || d < minDate!) minDate = d;
    if (maxDate == null || d > maxDate!) maxDate = d;
  }

  for (final prepared in preparedList) {
    for (final seg in prepared.segments) {
      final ov0 = prepared.ownerStartMs != null && prepared.ownerStartMs! > seg.startMs
          ? prepared.ownerStartMs!
          : seg.startMs;
      final ov1 = prepared.ownerEndMs != null && prepared.ownerEndMs! < seg.endMs ? prepared.ownerEndMs! : seg.endMs;
      if (seg.startMs == seg.endMs) {
        if (ov0 <= ov1) record(calendar.dateOfMs(seg.startMs));
      } else if (ov0 < ov1) {
        record(calendar.dateOfMs(ov0));
        final endAtBound = prepared.ownerEndMs != null && ov1 == prepared.ownerEndMs && !prepared.ownerEndInclusive;
        record(calendar.dateOfMs(endAtBound ? ov1 - 1 : ov1));
      }
    }
  }

  if (minDate != null && maxDate != null) return DateSpan(minDate!, maxDate!);

  for (final prepared in preparedList) {
    for (final row in prepared.measured) {
      final ms = row.reading.at.millisecondsSinceEpoch;
      if (prepared.ownerStartMs != null && ms < prepared.ownerStartMs!) continue;
      if (prepared.ownerEndMs != null &&
          (prepared.ownerEndInclusive ? ms > prepared.ownerEndMs! : ms >= prepared.ownerEndMs!)) {
        continue;
      }
      record(calendar.dateOfMs(ms));
    }
  }

  if (minDate != null && maxDate != null) return DateSpan(minDate!, maxDate!);
  return null;
}

/// Compute period distance, coverage, adaptive buckets and source readings.
PeriodDistance computePeriodDistance(
  Iterable<VehicleInput> vehicles, {
  required CalendarDate? start,
  required CalendarDate? end,
  bool activeOnly = false,
  PeriodCalendar calendar = const PeriodCalendar.utc(),
}) {
  final selected = [
    for (final v in vehicles)
      if (!(activeOnly && v.isArchived)) v,
  ];
  final preparedList = [for (final v in selected) _prepareVehicle(v, calendar)];

  final DateSpan? span;
  if (start == null || end == null) {
    span = _allTimeSpan(preparedList, calendar);
  } else {
    if (start > end) throw ArgumentError('start must be on or before end.');
    span = DateSpan(start, end);
  }

  if (span == null) {
    return PeriodDistance(
      start: null,
      end: null,
      granularity: AnalyticsGranularity.daily,
      distanceKm: null,
      estimated: false,
      minimum: false,
      hasDiscontinuity: false,
      coveredStart: null,
      coveredEnd: null,
      buckets: const [],
      vehicles: [
        for (final p in preparedList)
          VehiclePeriodDistance(
            vehicleId: p.vehicle.id,
            name: p.vehicle.name,
            archived: p.vehicle.isArchived,
            distanceKm: null,
            estimated: false,
            minimum: false,
            hasDiscontinuity: false,
            coveredStart: null,
            coveredEnd: null,
          ),
      ],
      readings: const [],
    );
  }

  final granularity = chooseGranularity(span);
  final windowStartMs = calendar.dayStartMs(span.start);
  final windowEndMs = calendar.dayStartMs(span.end.addDays(1));

  var totalExact = Rational.zero;
  var hasAny = false;
  var anyEstimated = false;
  var anyDiscontinuity = false;
  CalendarDate? covStartAll;
  CalendarDate? covEndAll;
  final vehicleSummaries = <VehiclePeriodDistance>[];
  final periodReadings = <PeriodReading>[];

  for (final prepared in preparedList) {
    final ev = _evaluateWindow(prepared, windowStartMs, windowEndMs);
    final (vCovStart, vCovEnd) = _coveredDates(ev, calendar);
    if (ev.distance case final dist?) {
      hasAny = true;
      totalExact += dist;
      anyEstimated = anyEstimated || ev.estimated;
      if (vCovStart != null && (covStartAll == null || vCovStart < covStartAll)) {
        covStartAll = vCovStart;
      }
      if (vCovEnd != null && (covEndAll == null || vCovEnd > covEndAll)) {
        covEndAll = vCovEnd;
      }
    }
    if (ev.hasDiscontinuity) anyDiscontinuity = true;

    final bounds = _clipBounds(prepared, windowStartMs, windowEndMs);
    vehicleSummaries.add(
      VehiclePeriodDistance(
        vehicleId: prepared.vehicle.id,
        name: prepared.vehicle.name,
        archived: prepared.vehicle.isArchived,
        coversWindow:
            bounds == null || (!ev.hasDiscontinuity && ev.coveredStartMs == bounds.$1 && ev.coveredEndAtBound),
        distanceKm: ev.distance == null ? null : _rationalToDecimal(ev.distance!),
        estimated: ev.estimated,
        minimum: ev.minimum,
        hasDiscontinuity: ev.hasDiscontinuity,
        coveredStart: vCovStart,
        coveredEnd: vCovEnd,
        coveredStartMs: ev.coveredStartMs,
        coveredEndMs: ev.coveredEndMs,
      ),
    );

    final inWindowIds = <String>{};
    if (bounds case (final effStart, final effEnd, final endInclusive)) {
      for (final row in prepared.measured) {
        final ms = row.reading.at.millisecondsSinceEpoch;
        final inBounds = endInclusive ? effStart <= ms && ms <= effEnd : effStart <= ms && ms < effEnd;
        if (inBounds) {
          inWindowIds.add(row.reading.id);
          periodReadings.add(PeriodReading(vehicleId: prepared.vehicle.id, measured: row, boundary: false));
        }
      }
    }
    for (final row in prepared.measured) {
      if (ev.boundaryReadingIds.contains(row.reading.id) && !inWindowIds.contains(row.reading.id)) {
        periodReadings.add(PeriodReading(vehicleId: prepared.vehicle.id, measured: row, boundary: true));
      }
    }
  }

  periodReadings.sort((a, b) {
    final t = b.measured.reading.at.compareTo(a.measured.reading.at);
    return t != 0 ? t : b.measured.reading.id.compareTo(a.measured.reading.id);
  });

  final buckets = <DistanceBucket>[];
  for (final bucketSpan in bucketsForSpan(span, granularity: granularity)) {
    final bStartMs = calendar.dayStartMs(bucketSpan.start);
    final bEndMs = calendar.dayStartMs(bucketSpan.end.addDays(1));
    var bTotal = Rational.zero;
    var bHas = false;
    var bEst = false;
    var bDisc = false;
    for (final prepared in preparedList) {
      final ev = _evaluateWindow(prepared, bStartMs, bEndMs);
      if (ev.distance case final dist?) {
        bHas = true;
        bTotal += dist;
        bEst = bEst || ev.estimated;
      }
      if (ev.hasDiscontinuity) bDisc = true;
    }
    buckets.add(
      DistanceBucket(
        start: bucketSpan.start,
        end: bucketSpan.end,
        distanceKm: bHas ? _rationalToDecimal(bTotal) : null,
        estimated: bHas && bEst,
        minimum: bHas && bDisc,
        hasDiscontinuity: bDisc,
      ),
    );
  }

  return PeriodDistance(
    start: span.start,
    end: span.end,
    granularity: granularity,
    distanceKm: hasAny ? _rationalToDecimal(totalExact) : null,
    estimated: hasAny && anyEstimated,
    minimum: hasAny && anyDiscontinuity,
    hasDiscontinuity: anyDiscontinuity,
    coveredStart: covStartAll,
    coveredEnd: covEndAll,
    buckets: buckets,
    vehicles: vehicleSummaries,
    readings: periodReadings,
  );
}
