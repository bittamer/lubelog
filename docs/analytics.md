# Odometrix dashboards and analytics

## Home

Default to the current month. Label headline totals “Recorded spending” and “Recorded cost/km” or the equivalent per mile. Show covered dates and included categories. Avoid repeating the gauge total above the trend chart. Surface overdue work near the top with a link to Care. On All vehicles, center monthly spending in the main gauge. Label the outer scale as calendar progress and compare spending with the equivalent elapsed period last month. Include distance, total cost per distance, spending trend, vehicle comparison, upcoming work and recent activity.

On a vehicle, prioritize overdue work, then the closest maintenance threshold. Show time or distance remaining and open Care on tap. Without a schedule, show the odometer and monthly distance without an artificial maximum. Include current odometer, monthly spending, distance, energy efficiency, total cost per distance, upcoming work and recent activity.

### All vehicles

Home opens the overview with two or more active vehicles. One active vehicle opens its own dashboard even when the garage contains archives. The calendar dial counts local days through today. Its signed spending change compares the same dates last month, ending on that month’s last day if shorter. Both periods need a recorded amount, verified history and matching currency. Missing amounts stay unknown.

Overview always includes archived vehicles within ownership dates, even after using **Active only** in Stats. Opening a metric inspects the same month and garage in Stats without changing the saved period. Active rows open individual dashboards. Archived contributors are labelled and lead to Stats. Expand a month in the six-month trend or select a recent entry to open its source.

Overview refreshes archived records on entry and after sync. It shows the last sync time, labels incomplete history and names unverified archives. Cached amounts remain visible when refresh fails. Partial history suppresses the change and cost per distance.

### Individual vehicle

Home uses the same local calculations as Stats, from the first of this month through today. Tap the distance dial, a recorded amount, a rate or an efficiency value to inspect that month in the corresponding Stats tab. This leaves the account’s saved Stats period unchanged. Distance shows its covered dates when they differ from the month so far. A maintenance schedule takes over the dial, bounded by its interval, and the distance moves below. Without one the dial has no progress scale. [Care](care.md#on-home) decides which work appears.

A single visit is enough to populate Recent activity, even without a price or reading. Open any of the three latest entries to see the original record. When at least two of the last six months have recorded payments, expand a month under Monthly spending to inspect its payments. A missing month contributes no bar. Pending changes and partial history are labelled.

Home metrics lets the owner hide spending, cost per distance, efficiency or the trend. This browser stores hidden choices under the account’s `dashboard_metrics` preference and clears them at sign-out. The dashboard adds no API fields.

## Stats

Use Costs, Energy, Distance and Maintenance tabs. Show spending trends and breakdowns, efficiency and unit prices, usage and reading history, and maintenance frequency, cost and intervals. Support individual vehicles and meaningful garage comparisons.

Default to the last six months and remember the preferred range per account under `stats_period`. Offer this month, last month, last 3, 6 or 12 months, this year, all time and custom dates. Adjust chart granularity to the inclusive day span: daily (`<= 31` days), weekly (`32–120` days, Monday-aligned), monthly (`121–731` days) and yearly (`> 731` days).

Include archived vehicles for their ownership periods (`purchased_at` through `sold_at`, or `archived_at` when `sold_at` is unset) in historical spending and distance. Offer an active-only filter in All vehicles mode. Exclude archived vehicles from active lists and reminders. Offline, use complete timestamped historical aggregates when available. Otherwise label partial results explicitly. Period distance parity between Python and Dart is verified by `fixtures/calculations/period_distance.json` ([ADR 33](adr/0033-period-distance-analytics.md)).

### Costs

Costs uses the Stats period, vehicle selector and Active only switch. Expand a vehicle, category or time bucket to inspect its payments and open the original record. Expense categories stay separate. A maintenance visit contributes its saved total, even if it lists individually priced work and supplies. Only buckets with recorded amounts appear. A free charge counts as a known zero. Pending payments are flagged, and refused records and amounts in other currencies are excluded.

Opening Costs requests the included archived histories and refreshes them after sync. The tab recomputes totals from the same local records that open in History. It shows the selected dates and last successful sync, identifies unverified archives and marks incomplete results partial. All time spans the first through last included payment.

Rates require positive distance and continuous coverage of every included vehicle's ownership within the period, down to the exact boundaries in [ADR 33](adr/0033-period-distance-analytics.md). Missing hours, discontinuities, incomplete history and mismatched periods suppress rates. Interpolated boundaries are labelled. Both runtimes check [the same spending examples](../fixtures/calculations/spend.json).

### Maintenance

Choose a task from visit descriptions, tags and work items. Matching ignores case and surrounding spaces. Each matching visit contributes its entire recorded invoice once, even when several labels match. Unknown totals count toward frequency and are identified separately. Switch between visit counts and recorded spending, tap a bar to narrow the visit list, then tap a visit to open its record. The headline and vehicle comparisons retain the full selected period.

Intervals compare consecutive matching visits on the same vehicle. A previous visit before the selected start can establish an interval without adding to spending. Days since the last matching visit run to the earliest of today, the period end and the end of ownership. Distance runs only to the latest counted reading by then, with its date shown. Both endpoints need counted readings on the same continuous segment. Missing readings and unresolved meter changes leave distance unknown. Partial offline history suppresses intervals and shows a notice. The local calculation includes pending saves and skips rejected records.

`GET /api/v1/garages/{garage}/analytics/maintenance/` accepts the Distance filters plus optional `task`. It returns available labels, visit counts, missing totals, recorded spending in the garage currency, adaptive buckets, per-vehicle summaries and source client IDs. Both implementations exercise [the same irregular history](../fixtures/calculations/maintenance_stats.json).

## Calculation rules

- Count each saved total once. Energy covers fuel and charging. Running costs add service, repairs and upgrades. Total costs add standalone expenses including taxes. Exclude vehicle purchases and sales throughout.
- Divide the appropriate cost by distance for the same period. For 1,000 km with Rp300,000 fuel, Rp150,000 maintenance, Rp500,000 registration and Rp50,000 parking, energy, running and total costs per km are Rp300, Rp450 and Rp1,000 respectively.
- Add up trips only between counted readings, across replacements and rollovers with a known end. A discontinuity adds nothing, and the vehicle distance is then shown as “at least”. Set-aside readings are flagged and not counted.
- Estimate boundary distances by linear interpolation between known cumulative readings. Never interpolate across unresolved meter discontinuities. Match cost and distance coverage or omit the rate. Mark estimates, show the last covered date and never extrapolate. Recalculate when readings change. Suppress rates with insufficient coverage or zero distance.
- Measure fuel economy between full tanks. Include intervening partial fills and the closing fill, excluding the opening fill. A missed fill or unknown volume breaks the interval. Only confirmed full tanks establish boundaries. Aggregate valid distance and fuel volume before calculating the preferred ratio.
- For plug-in hybrids show separate inputs and combined energy cost per distance. Avoid attributing all distance to either source. Report charging energy and consumption separately. Flag incomplete data. Compare efficiency only across compatible vehicles. Compare expenditure, energy cost per distance, total cost per distance, distance and maintenance spending across powertrains.
- Make metrics traceable to the contributing records. Defer generated commentary.

## Energy comparisons

The Energy tab groups fuel and charging records by vehicle for the selected period and ownership dates. Open **View energy records** to inspect the saved inputs. Quantities use separate units. The comparison uses each saved total once, including zero for free charging. Unknown amounts stay absent. A plug-in hybrid with only one recorded source shows partial coverage and its recorded spending.

The [shared examples](../fixtures/calculations/charging_usage.json) check litres, kWh, fuel cost, charging cost, combined cost, cost per kilometre, kilometres per kWh and partial coverage in that order. Times are milliseconds with a synthetic covered interval from 0 through 100. Django and Flutter calculate exact ratios. Flutter converts to preferred units for display. This local view uses existing timeline data and adds no API fields.

### Fuel in Energy

Select a vehicle or use All vehicles to see separate fuel results for the selected period. Expand an economy result to inspect its full-tank intervals, or an average unit price to see priced purchases. Select a fill to open the original record. Economy uses intervals ending in the period. Unit prices use purchases made in the period, even when no odometer reading is available. See [fuel intervals](adr/0035-fuel-intervals.md) for mixed grades, missing data and unit conversions.

## Export

Provide CSV for underlying records and filtered datasets plus a simple printable vehicle history. Defer customizable reports and elaborate PDF dashboards.

The button beside the title of History and Stats opens a sheet that repeats the selected vehicle, dates and filters. History saves every matching record or opens the printable page. Stats saves the records behind the open tab, or its results: totals, rates, vehicle and category sums, chart values and full-tank intervals. Records from Distance also say what each reading adds, and those from Maintenance how long and how far it was since the previous matching visit. A vehicle's own History exports that vehicle, which is how an archived one is taken along. The Maintenance export covers the chosen task and the whole period, even while a bar narrows the list.

Django makes both from every synced record, as [ADR 40](adr/0040-exports.md) explains. Totals can therefore differ from a device with partial history or waiting changes, and the sheet names those changes. The app needs a connection and saves no empty file. Review changes against the [export mockup](design/export.html).
