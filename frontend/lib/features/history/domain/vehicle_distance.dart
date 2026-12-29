import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart' show DistanceProblem, MeterChange;
import '../../../core/l10n/units.dart';

/// An odometer reading in exact kilometres. Rounding waits until the result is shown.
class Observation {
  Observation({
    required this.id,
    required this.at,
    required Decimal value,
    required DistanceUnit unit,
    this.change = MeterChange.none,
    Decimal? end,
  }) : km = unit.toKm(value),
       endKm = end == null ? null : unit.toKm(end);

  final String id;
  final DateTime at;
  final Decimal km;
  final MeterChange change;

  /// Where the odometer stopped before [change]: the old one's last reading, or the number at which
  /// it rolls over.
  final Decimal? endKm;

  /// Where the odometer before any change would stand now. Null when nobody knows.
  Decimal? get arrival => switch (change) {
    MeterChange.none => km,
    MeterChange.replacement => endKm,
    MeterChange.rollover => endKm == null ? null : endKm! + km,
  };

  /// Whether the odometer can have come here from [earlier] without going back. Compared to a tenth,
  /// because 160.9 km after 100 mi is the same place and not a step back.
  bool follows(Decimal earlier) {
    final limit = change == MeterChange.none ? km : endKm;
    return limit != null && _tenths(earlier) <= _tenths(limit);
  }

  /// At the same moment the old odometer comes before the new one, and the lower reading first. Ids
  /// come last, and the server knows the same ones.
  static int chronological(Observation a, Observation b) {
    for (final order in [
      a.at.compareTo(b.at),
      (a.change == MeterChange.none ? 0 : 1).compareTo(b.change == MeterChange.none ? 0 : 1),
      a.km.compareTo(b.km),
    ]) {
      if (order != 0) return order;
    }
    return a.id.compareTo(b.id);
  }
}

Decimal _tenths(Decimal value) => value.round(scale: 1);

/// A reading and what it says about the vehicle.
class Measured {
  const Measured(
    this.reading, {
    this.trip,
    this.distance,
    this.problem = DistanceProblem.none,
    this.restarted = false,
    this.minimum = false,
  });
  final Observation reading;

  /// Kilometres since the last counted reading. Null when there is none, or when nobody knows.
  final Decimal? trip;

  /// The vehicle's total so far. Null when the reading is not counted.
  final Decimal? distance;
  final DistanceProblem problem;

  /// Whether the odometer changed or fell by now, so that it no longer shows [distance].
  final bool restarted;

  /// Whether the vehicle may have covered more than [distance].
  final bool minimum;

  bool get counted => problem != DistanceProblem.outOfLine;
}

/// A reading that [neighbour] contradicts.
class Contradiction {
  const Contradiction(this.neighbour, {required this.below});
  final Observation neighbour;

  /// Whether the new reading is below an earlier one. Otherwise it is above a later one.
  final bool below;
}

/// How far a vehicle went, whichever odometer it had. See docs/adr/0019-vehicle-distance.md.
///
/// The server computes the same in backend/apps/records/distance.py. Both have to agree with
/// fixtures/calculations/vehicle_distance.json.
class VehicleDistance {
  const VehicleDistance._(this.readings);

  /// Add up trips between readings that agree. Never guesses a trip, and never a negative one.
  ///
  /// Where one reading alone contradicts its neighbours, it is set aside. Any other drop leaves an
  /// unknown distance. Both keep the total at or below what the vehicle really covered.
  factory VehicleDistance.measure(Iterable<Observation> observations) {
    final ordered = [...observations]..sort(Observation.chronological);
    final measured = <Measured>[];
    var last = _Point(null, Decimal.zero, Decimal.zero);
    // The counted reading before it, unless the odometer changed or broke off in between.
    _Point? before;
    for (final (index, reading) in ordered.indexed) {
      final following = index + 1 < ordered.length ? ordered[index + 1] : null;
      final changed = reading.change != MeterChange.none, arrival = reading.arrival;
      var problem = DistanceProblem.none;
      _Point? since;
      if (arrival == null) {
        problem = DistanceProblem.endUnknown;
      } else if (reading.follows(last.km)) {
        since = last;
      } else if (!changed && following != null && following.follows(last.km)) {
        measured.add(Measured(reading, problem: DistanceProblem.outOfLine));
        continue;
      } else if ((before, last.index) case (final earlier?, final wrong?) when reading.follows(earlier.km)) {
        measured[wrong] = Measured(ordered[wrong], problem: DistanceProblem.outOfLine);
        since = earlier;
      } else {
        problem = DistanceProblem.unexplainedDrop;
      }
      var total = last.total;
      Decimal? trip;
      if (since != null && arrival != null) {
        final covered = arrival > since.km ? arrival - since.km : Decimal.zero;
        total = since.total + covered;
        if (since.index != null) trip = covered;
      }
      measured.add(Measured(reading, trip: trip, distance: total, problem: problem));
      before = changed ? null : since;
      last = _Point(index, reading.km, total);
    }

    var restarted = false, minimum = false;
    return VehicleDistance._([
      for (final row in measured)
        Measured(
          row.reading,
          trip: row.trip,
          distance: row.distance,
          problem: row.problem,
          restarted: restarted = restarted || row.counted && (_changed(row) || row.problem != DistanceProblem.none),
          minimum: minimum = minimum || row.problem != DistanceProblem.none,
        ),
    ]);
  }

  static bool _changed(Measured row) => row.reading.change != MeterChange.none;

  /// Oldest first. The last one is what the odometer shows now.
  final List<Measured> readings;

  Measured? get latest => readings.lastOrNull;

  Measured? of(String id) => readings.where((row) => row.reading.id == id).firstOrNull;

  /// The last counted reading before [reading].
  Observation? previous(Observation reading) =>
      readings.where((row) => row.counted && Observation.chronological(row.reading, reading) < 0).lastOrNull?.reading;

  /// The neighbour that [added] contradicts, before anybody saves it.
  Contradiction? contradiction(Observation added) {
    if (previous(added) case final earlier? when added.arrival != null && !added.follows(earlier.km)) {
      return Contradiction(earlier, below: true);
    }
    final next = readings.where((row) => row.counted && Observation.chronological(row.reading, added) > 0).firstOrNull;
    // Where the odometer already broke off, a higher reading before it is what one would expect.
    if (next == null || next.problem != DistanceProblem.none || next.reading.follows(added.km)) return null;
    return Contradiction(next.reading, below: false);
  }
}

/// A counted reading. Without an index, the odometer as it left the factory.
class _Point {
  const _Point(this.index, this.km, this.total);
  final int? index;
  final Decimal km, total;
}
