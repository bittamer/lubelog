# Owner and vehicle decisions

The accepted [scope audit](owner-scope.md) supersedes earlier proposals for detailed tracking.

## Access and ownership

- Require accounts, streamline first setup, support persistent sessions and allow administrators to disable public registration. Support OpenID Connect with documented setup and integration testing for [Pocket ID v3](https://github.com/pocket-id/pocket-id/releases/tag/v3.5.0).
- Keep personal garages isolated in 1.0. Household sharing follows later. See [access and household sharing](access.md) for roles and account policies.
- Archive hides a vehicle from active views and stops reminders. Keep purchase and sale information on the vehicle. Support export. Permanent deletion is separate. The API refuses it with `permanent_deletion_unavailable` until [#7](https://github.com/bittamer/lubelog/issues/7) provides the recent-authentication check.

## Vehicles

- Require only class (car or motorcycle), display name and powertrain (combustion, hybrid, plug-in hybrid or battery electric). Show relevant energy sources, including both refueling and charging for plug-in hybrids.
- Keep optional identity, photos, useful specifications, ownership details, documents and notes. Defer extensive custom profiles.
- Use maintenance history and readings to track replacements and inspection observations.
- Accept historical entries and records without readings where appropriate. Check adjacent readings, warn on inconsistencies and account for replacements and rollovers separately from displayed readings.

## Logging and insights

See [record creation](record-creation.md) for the accepted capture rules.

- A maintenance visit can be a description and total. Allow optional invoice items and completion of linked reminders.
- Follow LubeLogger vehicle totals. Sum recorded service, repair, upgrade, tax and fuel costs. Imported stock purchases and consumption do not independently increase this total. Count each saved record total once, including any itemized costs already included. No separate cash and consumption ledgers. Include charging and standalone expenses as defined in [dashboard and analytics rules](analytics.md).
- Use one currency per garage. Lock it on the first monetary record and preserve original currency codes. Currency conversion is outside 1.0. Preserve original measurements and allow personal display units. Support English and Indonesian, including IDR formatting.
- Fuel entries support grade, volume, prices, station, odometer, partial tanks and missed fills. Charging supports location, energy, price, odometer, battery levels, duration, power and AC/DC. Show efficiency, cost per distance and trends only when supported by the data. Missing values are distinct from zero.
- Allow one-off reminders and recurring schedules by distance, time or whichever comes first. See [Care and notifications](care.md) for recurrence, completion and warning rules.
