# Care and notifications

Care supports one-off reminders, planned work, recurring maintenance and payments, and [cues on Home](#on-home). Completing work through a visit or expense advances its schedule. Snoozing moves an item below others in its group and hides its Home cue. [ADR 36](adr/0036-reminders.md), [ADR 37](adr/0037-maintenance-schedules.md) and [ADR 38](adr/0038-completion-by-record.md) explain the model, and [ADR 39](adr/0039-notifications.md) the [messages](#delivery).

## Schedules

Create a schedule from Care, while logging work or from a past record. Offer common tasks without prescribing service intervals. Use reliable history to suggest the last completion, or accept a next due date or distance directly without inventing past work.

Under **Add reminder**, choose **Repeats**. **From last time** counts from the last visit for the same task, which the form finds in History, or from a day its owner enters. **I know when** takes the next date or distance as it is. **Schedule next time** on a past visit opens the same form. **Schedule the next one** in the maintenance form opens it once the visit is saved. The visit is safe by then, even offline. The schedule itself needs a connection.

Support date, distance or whichever comes first. Default maintenance to the actual completion date and reading. Offer fixed targets in additional settings and default calendar renewals such as registration and insurance to fixed dates. For a 5,000 km interval due at 20,000 km, work performed at 19,500 km moves the target to 24,500 km under actual completion or 25,000 km under fixed recurrence.

When maintenance lacks a reading, accept the work and advance the calendar. Leave the distance baseline pending until supplied. Never silently substitute an older reading. Care marks such a schedule **Needs last reading** and keeps it under Upcoming unless its date is near. **Add last reading** on it opens the entry that lacks one. Saving the reading there supplies the distance and moves nothing else.

## Payments

Under **Add reminder**, choose **Payment** for insurance, tax or anything else to pay. Its category, label and usual amount fill in the expense form later and can all be changed there. **Schedule next time** on a past expense starts from what was paid. Insurance and registration keep their dates by default, so paying early still leads to the same day next period. **More settings** can count from the payment instead. A reminder never counts as spending. Only a saved expense does.

## Completion

**Log this work** or **Log this payment** opens the form with what the reminder says. Coming back to it later goes on with the same draft. The form lists what the entry **Completes** with the next date and distance. It also offers reminders whose title matches the work, or whose category and label match the payment, and chooses one by itself if it is the only match and the entry is from today. A payment or service that keeps fixed dates is not chosen while its last period still runs, so everyday parking never pays for a parking space months ahead. A form started with **Repeat** chooses none. One visit can complete several.

An entry from an earlier day, or a correction that would move a schedule, first asks for confirmation. After a correction the next date and distance follow the record unless their owner has changed them since. Undoing or deleting the entry opens the reminder again, unless its schedule has changed since.

This works offline. Care shows the next occurrence at once, marked **Not synced yet**, and another entry can complete that one too. Snoozing, rescheduling and the other actions wait for the sync. If something else had completed the reminder by then, the entry stays in History with a note, and the schedule moves only once.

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

Create a reminder from Care or from a note in History, which fills in its text and vehicle. A date, an odometer reading or both make it due. Without a reading to measure from, a distance alone stays in Upcoming and asks for one. Archived vehicles have no place in Care, and restoring one brings its reminders back. Reminders and plans [from LubeLogger](migration.md#reminders-and-plans) behave like any other.

[Completing](#completion) opens a prefilled maintenance or expense form. Ordinary one-offs can be marked done without a record. Snooze suppresses notifications temporarily. Reschedule changes the target. Support editing, pausing recurring schedules and deleting reminders or schedules. Pausing keeps the date and distance, even when they pass. Editing how often work repeats leaves the next target alone.

## On Home

Home names one piece of work near the top, and tapping it opens Care. Overdue work comes first, then due and due soon, then whatever has the nearest date or distance. Work on track appears too, in quiet colors, so that an owner who logs two services a year still sees the next one. A line counts how many others need attention.

To order a date against a distance, 500 km counts as 30 days, using the default warning caps. Home and Care use this comparison only for sorting. It never changes a due date, a warning or a displayed distance.

| Where | What it shows |
| --- | --- |
| All vehicles | The most urgent work of all active vehicles, above the calendar dial. Tapping it opens Care for all of them. |
| Vehicle, repeating work | A gauge from zero to one whole interval in place of the distance dial, with the warning marked. Past the target the needle rests on zero and the text says how far. Distance this month moves below. |
| Vehicle, one-off work | The cue under the distance dial or the photo. Without an interval there is no maximum, so no gauge. |
| Vehicle, nothing scheduled | The distance dial, which has no maximum either. |
| Vehicle selector | Under each vehicle its most urgent work, if it needs attention. Tapping it chooses the vehicle and opens Care. |

Paused, snoozed and planned work, work that waits for a reading and archived vehicles raise no cue. An old reading is labelled with its age, beside the last known distance. Every cue says its status in words and works without a connection. If the reminders have never reached the device, Home says so. Review changes against the [cue mockup](design/care-cues.html).

## Delivery

Each person chooses under **Settings > Notifications**, for all their devices. Every choice is saved at once and needs a connection. Compare changes with the [notifications mockup](design/notifications.html).

| Choice | Default | What it does |
| --- | --- | --- |
| Count on Care | On | Shows in the navigation how many things need attention, in the color of the most urgent. It works offline. |
| Messages with ntfy | Off | Sends one message each time something becomes due soon, due or overdue. Offered if the administrator [set ntfy up](local-setup.md#send-messages-with-ntfy). |
| Vehicles | All | **Only chosen** limits the count, the messages and the odometer prompt to some vehicles. Home still shows every vehicle. |
| Odometer prompt | Off | Asks every 7, 14, 30 or 90 days for the vehicles nobody noted a reading for in that time. |

Snoozed and paused work, planned work and archived vehicles are never counted or sent. The same goes for a distance without a reading to measure from. After a snooze or pause, a message goes out only if the status is new since the last one. A new date or distance starts again. Undoing a completion doesn't repeat a message.

Turning messages on sends one for each thing that needs attention already, which also shows that they arrive. The day begins at midnight in the time zone of the device that changed a preference last, and so do messages about dates. The ntfy app can mute a topic at night.

A message that ntfy refuses, or that finds no server, is tried again after five minutes, then at growing intervals of up to six hours. If it may have arrived, it is not repeated. The settings page says when the last one may have been lost. Nothing else depends on delivery.

The odometer prompt appears in Care, below what needs attention, and through ntfy if that is on. Its days count from the day it was chosen. A reading of any kind answers it, including one with a fill-up or a visit. It never adds to the count.

Defer digests, quiet hours, web push, SMTP, webhooks and native push. Avoid inactivity nudges, streaks and achievements.
