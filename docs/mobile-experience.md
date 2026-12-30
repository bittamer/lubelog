# Odometrix mobile experience

## Launch and navigation

A fresh launch opens Home in All vehicles for the last active garage. With one active vehicle, open its dashboard directly. The overview summarizes total spending, spending by vehicle, distance, upcoming maintenance and recent activity. Keep it compact. Vehicle dashboards provide detail.

Use a bottom bar on phones and an adaptive rail on larger screens. Home, History, Care and Stats are destinations. Add is a prominent central action. The header provides access to the selector, vehicle profiles, documents, garage management and settings.

The selector opens a sheet with photos, names, odometers and maintenance indicators, plus actions to add vehicles and manage the garage. Keep the overview reachable here. Switching between vehicles and All vehicles preserves the current destination. All vehicles combines the timeline and maintenance queue across the garage and supports aggregate spending and comparisons in Stats.

Windows at least 720 px wide get the rail. Settings is not a destination. The header button opens it and returns to the last destination, linking directly to personal garage settings (`/settings/garage`), vehicle documents, notifications, sync and storage, sessions and About. Sheets have addresses of their own, such as `/history/add`, so Back closes the sheet and leaves the page underneath alone. Review changes to the shell against the [app shell mockup](design/app-shell.html), changes to settings and personal garage against the [settings mockup](design/settings.html), changes to vehicle screens against the [vehicles mockup](design/vehicles.html), changes to notifications and the count on Care against the [notifications mockup](design/notifications.html), changes to files and their viewer against the [attachments mockup](design/attachments.html), and changes to sessions, confirming and deleting against the [sessions mockup](design/sessions-security.html).

Manage vehicles lists active and archived ones. Choosing from the selector on one of those pages returns to the last destination.

## Vehicle dashboard

Prioritize identity, odometer and urgent work. Surface recorded cost per distance, efficiency, spending and distance metrics, then trends, upcoming work and recent activity. Offer sensible defaults and metric visibility controls. Defer section reordering. Omit irrelevant metrics and empty charts. Where useful, explain what additional reading would unlock a calculation.

## Capture

Add opens an action sheet for fuel, charging, maintenance, expense, odometer and note entries. From All vehicles, show a prominent vehicle selector at the top of the sheet, initially set to the last used vehicle. Filter energy actions by its powertrain. Create reminders from Care or a related record.

Use full-screen forms for creation and editing, with an accessible save action, appropriate keyboards, sensible defaults, derived values and expandable details. Preserve drafts and support browser Back. Keep short interactions in sheets.

Review changes to capture, the timeline and sync status against the [odometer reading mockup](design/capture-reading.html), and warnings, replacements, rollovers and vehicle distance against the [meter changes mockup](design/meter-changes.html). The vehicle's dashboard shows its distance beside the odometer only once the two differ. The five-second target runs from tapping Add to the confirmed save, and `tools/e2e.sh` measures it.

Review Care, its reminder sheet, form and schedules against the [Care mockup](design/care.html). Urgent work comes first on the page, and each status has its own icon and words beside its color. Review its cues on Home and in the selector against the [cue mockup](design/care-cues.html).

Review visits against the [maintenance mockup](design/maintenance.html). The first suggestion fills an empty description. With a description in place, a different suggestion adds a task. The save action stays above the keyboard. The [browser check](../tools/e2e/test_maintenance.py) times a suggested oil change with a total from Add to the save confirmation against a fifteen-second target.

Review changes to what the app shows without the server, and to partial months, against the [offline garage mockup](design/offline-garage.html). Being offline shows as one small icon in the header, never as a banner. Say that something is not on this device only where it would otherwise look empty or complete.

## History and analysis

Review changes to the unified timeline, search, filters and wide table layout against the [history mockup](design/history.html). Tapping an entry opens it in a sheet with its files, and returning restores filters and scroll position.

Group the unified timeline by month with recorded spending totals. Provide category, date, tag and fuel grade filters, description and note search, and dense tables on wider screens. Restore filters and scroll position when returning from a detail or attached receipt.

Review the export sheet and the printable history against the [export mockup](design/export.html).

Let owners inspect chart values and dates, follow metrics through breakdowns to contributing records and change periods without losing the metric. Remember the preferred analytics period, units, display preferences and dashboard settings. Review changes to Stats and the Distance tab against the [Stats mockup](design/stats.html).

## Visual design

Design dark mode first, with a light theme for outdoor use and support for the system preference. Pair a legible sans-serif interface with technical display type for major readings. Use tabular numerals and quieter units.

Use compact vehicle photos on Overview, larger photos on individual dashboards, thumbnails in selectors and timelines, and class-specific silhouettes when photos are absent.

Use sparklines for compact trends, lines for measurement history, bars for totals and comparisons, stacked bars for composition over time, and occasional donuts for breakdowns. Reserve gauges for bounded quantities such as remaining service intervals. Show changes against a previous period with numeric deltas.

Keep transitions brief when switching vehicles, changing chart periods or opening sheets. Provide clear save feedback and respect reduced motion.

## Selected visual direction

Use the [Signal orange hybrid](design/odometrix-hybrid.html) in dark and light modes. Keep the density of the hybrid, combining Cluster’s condensed numerals, drum odometers and recessed gauge faces with Telemetry’s charts and compact comparison rows. Use orange for primary actions, with separate red and amber indicators for overdue and upcoming work. Use the [compact gauge study](design/odometrix-signal.html) for sizing. Apply the [approved dashboard corrections](analytics.md) for labels, overdue work and repeated totals.

See [offline use and synchronization](offline.md) for device storage, retries and the conflict-resolution screen.
