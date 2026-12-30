# Care and notifications

**Built so far:** one-off reminders and planned work, with the groups, warnings, snoozing, rescheduling and completion without a record described below. [ADR 36](adr/0036-reminders.md) explains the model. Recurring schedules, individual warning distances, pausing and stale readings come with [#37](https://github.com/bittamer/lubelog/issues/37), completion through a record with [#38](https://github.com/bittamer/lubelog/issues/38), cues on Home with [#39](https://github.com/bittamer/lubelog/issues/39) and alerts with [#40](https://github.com/bittamer/lubelog/issues/40). Until then a snooze only marks a reminder and moves it below the others in its group.

## Schedules

Create a schedule from Care, while logging work or from a past record. Offer common tasks without prescribing service intervals. Use reliable history to suggest the last completion, or accept a next due date or distance directly without inventing past work.

Support date, distance or whichever comes first. Default maintenance to the actual completion date and reading. Offer fixed targets in additional settings and default calendar renewals such as registration and insurance to fixed dates. For a 5,000 km interval due at 20,000 km, work performed at 19,500 km moves the target to 24,500 km under actual completion or 25,000 km under fixed recurrence.

When maintenance lacks a reading, accept the work and advance the calendar. Leave the distance baseline pending until supplied. Never silently substitute an older reading. Follow the [record creation rules](record-creation.md) for linked completion and backdated records.

## Status and readings

Use the most urgent applicable threshold. Show an icon and text alongside color.

| Status | Condition | Color |
| --- | --- | --- |
| On track | Outside the warning window | Neutral |
| Due soon | Within the warning window before the target | Amber |
| Due | Target reached | Orange |
| Overdue | Target exceeded | Red |

Warn at 10% of the interval, capped at 500 km or 30 days. Default one-off warnings to 100 km or seven days. Allow individual overrides.

Defer forecasts. Show the reading age when relevant. After 30 days by default, flag potentially stale distance status, retain the last known distance remaining and offer a reading update. Keep the stale threshold configurable and evaluate dates independently.

## Care list

Group due soon, due and overdue items under Needs attention. Later scheduled items belong in Upcoming. Planned holds simple unscheduled reminders with optional notes. Add a threshold to schedule one or log the work directly. Keep completed work in History.

Create a reminder from Care or from a note in History, which fills in its text and vehicle. A date, an odometer reading or both make it due. Without a reading to measure from, a distance alone stays in Upcoming and asks for one. Archived vehicles have no place in Care, and restoring one brings its reminders back.

Complete opens a prefilled maintenance or expense form. Ordinary one-offs can be marked done without a record. Snooze suppresses notifications temporarily. Reschedule changes the target. Support editing, pausing recurring schedules and deleting reminders or schedules.

## Delivery

Use in-app indicators and optional ntfy in 1.0. Use global preferences with optional vehicle subscriptions.

Notify once on entering each of due soon, due and overdue. Cancel pending notifications on completion. Defer digests, quiet hours, web push, SMTP, webhooks and native push.

Offer an optional periodic odometer prompt, off by default. Avoid inactivity nudges, streaks and achievements.
