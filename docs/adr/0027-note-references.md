# Link notes to confirmed records on the same vehicle

A note stores its text in the shared record and its tags and optional reference in a one-to-one detail. Mileage belongs to the same record under [ADR 10](0010-shared-record-with-typed-details.md). It contributes one observation even after replay.

Use the target's server ID for the reference. A device can choose from synced records it already holds while offline. This avoids ordering dependencies between pending submissions. The tradeoff is that new work must sync before it can be selected.

When saving a new link, check the garage, vehicle and absence of a deletion together, under a lock. Give the same validation error for every unavailable target. An exact retry of an accepted submission succeeds even after the target has been removed. History resolves a link only within the same garage and vehicle. If the target is absent, keep the note readable and show that the record is unavailable.
