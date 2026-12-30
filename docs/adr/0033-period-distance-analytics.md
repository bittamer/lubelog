# Calculate period distance with linear interpolation inside continuous segments

Period distance builds directly on [vehicle distance](0019-vehicle-distance.md) without storing derived aggregates.

## Rules

- **Half-open calendar windows**: an inclusive date range `[start, end]` evaluates over `[start 00:00, (end + 1 day) 00:00)` in the requested time zone.
- **Continuous segments only**: counted readings form continuous segments where `trip_km` is known (including replacements with a known end and rollovers). Out-of-line readings are set aside and ignored by interpolation.
- **No extrapolation**: coverage never extends before the first counted reading or after the last counted reading. A single reading or an empty range yields `null`, never `0`.
- **No interpolation across discontinuities**: gaps created by `unexplained_drop` or `end_unknown` add zero distance and are never interpolated. Any period or bucket that overlaps a discontinuity and also has covered distance is marked `minimum` (“at least”).
- **Ownership clipping**: a vehicle's effective window is clipped to `[purchased_at 00:00, (sold_at + 1 day) 00:00)` or, when `sold_at` is unset on an archived vehicle, `archived_at`. Archived vehicles participate in historical garage totals by default and are excluded when `active_only` is enabled.
- **Adaptive granularity**: inclusive day spans select `daily` (`<= 31` days), `weekly` (`32–120` days, Monday-aligned and clipped), `monthly` (`121–731` days, clipped) or `yearly` (`> 731` days, clipped).
- **Exact parity across runtimes**: both `backend/apps/analytics/distance.py` (Python `Fraction`) and `frontend/lib/features/statistics/domain/period_distance.dart` (Dart `Rational`) sum exact segment fractions and round half away from zero to at most 7 decimal places only at the final step. Both suites validate every case in `fixtures/calculations/period_distance.json`.

## Matching energy records to distance

Retain the covered instants in each vehicle’s in-memory result. Calendar dates alone cannot identify a charge after the final reading on the same day. Show distance rates only for positive, continuous distance with every selected energy entry inside the covered instants. A missed fill or incomplete local scope suppresses rates. The displayed dates describe the measured portion of the period.

Cost per distance requires a known cost for each entry in one currency. Battery electric efficiency independently requires all kWh quantities and no fuel records. This allows cost-only entries to contribute to recorded spending and unpriced charges to contribute to efficiency. Plug-in hybrids never receive a distance-per-kWh estimate.
