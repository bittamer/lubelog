# Second owner scope audit

**Accepted for 1.0.** This review sets the release boundary for the [implementation specification](specification.md). Detailed interactive analytics remain a core investment.

## Release boundary

An owner should be able to record a fill-up in a few seconds, find a receipt months later, understand recorded costs and know when work is due. Use those tasks to decide what ships first. Keep the approved visual density where data exists. Never make more data entry the price of using the app.

Deliver safe import, export, backup and restore ahead of sharing. Build the conflict screen for failed submissions with sync. Extend it for household duplicates when sharing arrives. Keep isolation, permission checks and retry safety from the start.

## Apply the feature test

| Owner question | Smallest useful answer | After 1.0 |
| --- | --- | --- |
| What did I spend at the workshop? | Description, optional total, date and receipt. Optional task labels answer when work was last done. | Quantity, unit-price and discount editor, separate categories per invoice line |
| What do I need to do? | One Care list for reminders and unscheduled intentions. Attach completed work to a recurring rule. | Estimated project costs and automatic distance-based due-date forecasts |
| Can I see how costs are changing? | Monthly trend, breakdown, drill-down and useful vehicle comparisons in the approved dashboard. | Reordering sections per vehicle and automatic written insights |
| Will I remember a renewal? | In-app indicators plus one optional delivery channel. Use ntfy when configured. | Multiple delivery adapters, weekly digests and individual quiet-hour controls |
| Can I recover a failed upload? | Quiet indicator and the dedicated conflict screen when action is needed. Keep queued files and drafts. | An offline document library and manual cache controls beyond basic usage and clearing |
| Can my partner log fuel? | Each account has its own personal garage in 1.0. | Shared garages, roles and invitations |

Keep Pocket ID, HTTPS, backup verification, local images, restore tests and offline recovery. These protect users without asking them to maintain more records. Keep engineering checks local and proportional to the changed behavior.

## Required data quality and usability rules

1. Use “Recorded spending” and “Recorded cost/km” with visible dates and included categories. Do not assume complete ownership costs.
2. A cost-only fill contributes to spending but breaks the fuel interval. Offer Full, Partial and Unknown. Default to Unknown on each new entry.
3. If spending is current through the 28th and mileage stops on the 12th, do not divide those figures. Use matching coverage or omit the rate. Never interpolate across an unresolved odometer discontinuity.
4. Historical totals include archived vehicles, whose records may be absent offline. Use a complete cached result with its timestamp or mark the period incomplete. Never present an active-only subtotal as the garage total.
5. A plug-in hybrid can use two energy sources over the same distance. Show separate recorded inputs and combined energy cost per distance. Avoid implying that either source alone powered all recorded travel.
6. Keep the compact dial, show spending once and put an actionable overdue cue near the top. The chart shows the historical trend.
