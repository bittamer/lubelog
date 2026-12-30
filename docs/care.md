# Care and notifications

**Built so far:** one-off reminders, planned work and recurring schedules, with the groups, warnings, snoozing, pausing, rescheduling, stale readings and completion of one-offs without a record described below. [ADR 36](adr/0036-reminders.md) and [ADR 37](adr/0037-maintenance-schedules.md) explain the model. Completion through a record, which moves a schedule on, comes with [#38](https://github.com/bittamer/lubelog/issues/38), cues on Home with [#39](https://github.com/bittamer/lubelog/issues/39) and alerts with [#40](https://github.com/bittamer/lubelog/issues/40). Until then a snooze only marks a reminder and moves it below the others in its group, and an owner moves a schedule on with **Reschedule**.

## Schedules

Create a schedule from Care, while logging work or from a past record. Offer common tasks without prescribing service intervals. Use reliable history to suggest the last completion, or accept a next due date or distance directly without inventing past work.

Under **Add reminder**, choose **Repeats**. **From last time** counts from the last visit for the same task, which the form finds in History, or from a day its owner enters. **I know when** takes the next date or distance as it is. **Schedule next time** on a past visit opens the same form. **Schedule the next one** in the maintenance form opens it once the visit is saved. The visit is safe by then, even offline. The schedule itself needs a connection.

Support date, distance or whichever comes first. Default maintenance to the actual completion date and reading. Offer fixed targets in additional settings and default calendar renewals such as registration and insurance to fixed dates. For a 5,000 km interval due at 20,000 km, work performed at 19,500 km moves the target to 24,500 km under actual completion or 25,000 km under fixed recurrence.

When maintenance lacks a reading, accept the work and advance the calendar. Leave the distance baseline pending until supplied. Never silently substitute an older reading. Care marks such a schedule **Needs last reading** and keeps it under Upcoming unless its date is near. Follow the [record creation rules](record-creation.md) for linked completion and backdated records.

## Status and readings

Use the most urgent applicable threshold. Show an icon and text alongside color.

| Status | Condition | Color |
| --- | --- | --- |
| On track | Outside the warning window | Neutral |
| Due soon | Within the warning window before the target | Amber |
| Due | Target reached | Orange |
| Overdue | Target exceeded | Red |

Warn at 10% of the interval, capped at 500 km or 30 days. Default one-off warnings to 100 km or seven days. Allow individual overrides under **More settings**, which the cap does not limit. Zero waits for the target itself. A month counts as 30 days and a year as 365 for the 10%, rounded down to whole days, so weekly work has no warning by date unless its owner sets one.

Defer forecasts. Show the reading age when relevant. After 30 days by default, flag potentially stale distance status, retain the last known distance remaining and offer a reading update. Keep the stale threshold configurable and evaluate dates independently. **Settings** offers 14, 30, 60 or 90 days for each account on each device. A reading is stale the day after that.

## Care list

Group due soon, due and overdue items under Needs attention. Later scheduled items belong in Upcoming. Planned holds simple unscheduled reminders with optional notes. Add a threshold to schedule one or log the work directly. Paused schedules come last. Keep completed work in History.

Create a reminder from Care or from a note in History, which fills in its text and vehicle. A date, an odometer reading or both make it due. Without a reading to measure from, a distance alone stays in Upcoming and asks for one. Archived vehicles have no place in Care, and restoring one brings its reminders back.

Complete opens a prefilled maintenance or expense form. Ordinary one-offs can be marked done without a record. Snooze suppresses notifications temporarily. Reschedule changes the target. Support editing, pausing recurring schedules and deleting reminders or schedules. Pausing keeps the date and distance, even when they pass. Editing how often work repeats leaves the next target alone.

## Delivery

Use in-app indicators and optional ntfy in 1.0. Use global preferences with optional vehicle subscriptions.

Notify once on entering each of due soon, due and overdue. Cancel pending notifications on completion. Defer digests, quiet hours, web push, SMTP, webhooks and native push.

Offer an optional periodic odometer prompt, off by default. Avoid inactivity nudges, streaks and achievements.
