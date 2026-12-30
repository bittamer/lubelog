# Vehicle ownership

Owners track the use, upkeep and cost of their vehicles over time.

## Language

**Fill-up**:
A single occasion when fuel is added to a vehicle, including a partial tank. Full, Partial and Unknown describe the tank after this purchase. A missed fill-up means fuel was added since the last recorded purchase without being logged.

**Fuel grade**:
The owner's name for a kind of fuel, such as RON 92. A previous price for the same grade and unit can be offered at the next fill-up.
_Avoid_: Gas record

**Odometer reading**:
The cumulative distance displayed by a vehicle’s odometer at a particular time.
_Avoid_: Trip distance

**Reminder**:
A prompt for work, payment or another vehicle task due on a date, at an odometer reading or when either threshold is reached.

**Snooze**:
A temporary pause in notifications that leaves the due date and distance unchanged. Rescheduling ends it.
_Avoid_: Postpone

**Completion**:
A visit or payment that finishes one or more reminders when it is saved. A schedule then moves on to its next occurrence.
_Avoid_: Mark done

**Payment reminder**:
A reminder for something to pay, with a category and perhaps a usual amount for the expense form. It is not an expense and never counts as spending.
_Avoid_: Recurring expense, bill

**Mark done**:
To close a reminder without a record. History and spending stay as they are.

**Reschedule**:
A change to the date or distance at which a task is due.

## Ownership and access

**Garage**:
A collection of vehicles owned as a group by a person or household. Each vehicle belongs to one garage at a time.
_Avoid_: Vehicle list

**Personal garage**:
The garage each user receives when joining. A user has exactly one.

**Owner**:
The one member responsible for a garage, its vehicles and its settings.

**Member**:
A user who belongs to a garage. The Member role grants record and reminder management within that garage.

**Viewer**:
A user who can see a garage without changing anything in it.

**Administrator**:
A user who runs the installation and its accounts. The role grants no access to garages.
_Avoid_: Owner, operator

**Identity provider**:
The service that confirms who someone is, such as Pocket ID. An installation uses at most one.
_Avoid_: SSO, OAuth server

**Provider identity**:
The issuer and subject by which an identity provider names one person. It opens exactly one account.
_Avoid_: Email, linked email

**Session**:
One browser where an account is signed in. Its owner sees it as a device and can end it.
_Avoid_: Login, token

**Shared device**:
A device other people use too, as said at sign-in. Its session ends sooner.

**Recent proof**:
A sign-in or confirmation a few minutes old at most, which sensitive actions need.
_Avoid_: Sudo mode, step-up

**Recovery link**:
A link an operator makes on the server that signs one administrator in once.
_Avoid_: Magic link, password reset

**Temporary administrator**:
An administrator an operator creates to regain access. It stops working by itself.

**Vehicle**:
A car or motorcycle, including an electric car or motorcycle.

**Powertrain**:
What a vehicle runs on: combustion, hybrid, plug-in hybrid or battery electric. It decides whether fuel, charging or both can be logged.

**Active vehicle**:
A vehicle in current use. It appears in the selector, on Home and when adding a record.

**Archived vehicle**:
A vehicle hidden from active use with everything it holds kept. Its owner can restore it.
_Avoid_: Deleted vehicle

## Installation

**Administration**:
The pages at `/admin/` where administrators manage accounts and installation settings. They never show what a garage holds.
_Avoid_: Backend, dashboard, admin panel

**Installation settings**:
What administrators decide for everybody, such as the default language. An owner's own choices are not among them.
_Avoid_: Configuration, deployment settings

**Deployment settings**:
What the server is started with, including every secret. The administration shows them but cannot change them.

**Database-only backup**:
A copy of accounts, sessions and records without photos or attachments, made by hand.
_Avoid_: Full backup

**Complete backup**:
A copy of the database, every original photo and attachment, and the deployment settings that are not secret, in one archive.
_Avoid_: Full backup, snapshot

**Scheduled backup**:
A complete backup the installation makes by itself and deletes once enough newer ones exist.

**Copy of a backup**:
The same archive at a destination away from this server. It counts once every byte was read back.
_Avoid_: Replica, sync, remote backup

**Destination**:
The S3-compatible storage that holds copies of backups, such as IDrive e2. Only the worker knows where it is.
_Avoid_: Cloud, remote

**Recovery point**:
The complete backup made right before an upgrade, together with the image that made it. Both are needed to go back.
_Avoid_: Snapshot, rollback, restore point

**Manifest**:
The list inside an archive that says what it holds, from which version, and how to tell that it is undamaged.

**Background job**:
Work the installation does by itself, such as removing expired sessions.
_Avoid_: Task, planned work

## Moving from LubeLogger

**Legacy installation**:
The LubeLogger installation somebody moves from: its database and its media directory. Odometrix only ever reads it.
_Avoid_: Old app, backup

**Migration preview**:
What an import would do, shown before anything is imported: owners, counts, unsupported fields, missing files and open decisions.
_Avoid_: Dry run, test import

**Legacy user**:
An account in the legacy installation. An operator says which account here is the same person. Equal names prove nothing.

**Shared vehicle**:
A vehicle several legacy users can open. LubeLogger does not say who owns it, so an operator decides.

**Legacy import**:
Adding what a legacy installation holds to the garages chosen for it. It adds everything it covers or nothing, and repeating it adds nothing twice.
_Avoid_: Sync, restore

**Adjusted reading**:
A legacy reading that LubeLogger stored with something added, so that a replaced odometer seems to go on. An import turns it back into what the meter showed.
_Avoid_: Corrected reading

**Legacy plan**:
Intended work from LubeLogger's planner. Unfinished, it becomes planned work. Finished, it is archived, because the visit that LubeLogger made of it is imported as a record.
_Avoid_: Completed reminder

**Conversion**:
A legacy value that an import changes or leaves empty, such as a price of 0 that becomes unknown. The report names each one.

**Legacy archive**:
A portable file with everything the legacy installation holds, except secrets. It is the only place for what has no counterpart here, and needs neither program to be read.
_Avoid_: Backup, export

**Reconciliation**:
The final comparison of the legacy installation with what is here, before somebody switches. It explains every figure that differs and fails if anything is lost.
_Avoid_: Verification, sync

**Deliberate difference**:
A figure or value that is not the same in both because Odometrix has another rule for it. Data that LubeLogger never had is missing, not different.
_Avoid_: Discrepancy, error

**Loss**:
A record, file or figure that differs while no rule, no gap in the source and no correction explains it. It speaks against switching.

## History

**Vehicle timeline**:
The chronological history of one vehicle across all record types.

**Record**:
An entry describing something that happened or was observed. Its type is energy, maintenance, expense, reading or note.

**Draft**:
Incomplete form values and selected files kept on this device for the owner to finish. Each account can resume one new entry per vehicle and record type. A draft does not appear in history or wait for submission.

**Repeat**:
Start a new draft on the same vehicle using editable suggestions from a saved record. The owner confirms a new event by saving it.

**Note**:
A timestamped observation about a vehicle. It can carry tags, an odometer reading, files and a reference to another record on that vehicle.

**Pending record**:
A record that is safe on the device that made it but not yet confirmed by the server.
_Avoid_: Draft, unsaved record

**Unsent record**:
A pending record whose first upload has not started. Its owner can still correct it offline.

**Stale edit**:
A proposed correction to a version that has since changed. It stays separate from the timeline until someone reviews and saves it.

**Synced record**:
A record the server has confirmed.

**Device copy**:
What a device keeps of a garage the server also has, to open it without the server. Losing it costs a download.
_Avoid_: Backup, offline data

**Sync cursor**:
The position through which a device has saved the server’s changes for one garage.

**Provisional occurrence**:
The next occurrence as a device works it out from a record that has yet to sync. Only another record can complete it until then.
_Avoid_: Draft

**Tombstone**:
The identifier of a removed record or attachment, retained so other devices can drop their copies.

**Partial month**:
A month in History with records that are not on this device.
_Avoid_: Empty month, incomplete history

**Refused record**:
A pending record the server turned down. It stays on its device with the reason.
_Avoid_: Lost record, failed save

**Entry from another version**:
A pending record that this version of the app cannot read. It is not sent, and waits in Needs attention for export, discard or a version that knows it.
_Avoid_: Corrupt record, refused record

**Likely duplicate**:
Two independently entered records with different submission IDs that match on vehicle, type, time, cost or reading. Both remain intact until the owner chooses to keep both or remove one.
_Avoid_: Replay, retry

**Needs attention**:
The conflict-resolution screen opened from sync status for reviewing refused records, refused files, stale edits and likely duplicates. In Care the same words name the group of work that is due soon, due or overdue.

**Attachment**:
A photo or PDF kept with one record or with a vehicle itself.
_Avoid_: Upload, media

**Vehicle document**:
An attachment of the vehicle itself, such as its registration or insurance.

**Pending file**:
An attachment that is safe on the device that added it but not yet confirmed by the server. That device has the only copy.

**Pending export**:
A private download of one account’s unconfirmed records, files, drafts and proposed edits on this device. Downloading it leaves the work in place.

**Export**:
A spreadsheet the server makes from its own records for the selected vehicle, dates and filters. It holds either the records or the results Stats draws from them.
_Avoid_: Report, backup, pending export

**Printable history**:
A plain page with the records History shows, for paper or a PDF.
_Avoid_: Report

**Cached copy**:
A file on a device that the server has too. It can be deleted whenever room is needed.

**Energy record**:
A fill-up or charging session.

**Charging session**

One plug-in event with energy delivered in kWh, a known total cost, or both. Power in kW describes how quickly the vehicle charged. A free session has a known cost of zero.

**Charging tariff**

The price per kWh at a charging location. An owner can reuse a previous rate to calculate a session total.

**Maintenance record**:
One visit for service, repair or an upgrade. Its optional total is the amount spent, including any work items.

**Expense record**:
A confirmed standalone payment such as insurance, registration, parking or a toll. Its total counts once toward total cost.

**Expense category**:
The kind of payment. Owners can add their own label within a category, such as “Station” under Parking.

**Planned work**:
An unscheduled reminder for work the owner intends to perform.

**Maintenance task**:
A named kind of work such as an oil change. A single visit can cover several tasks, and the same task can recur across visits.

**Maintenance interval**:
The elapsed calendar days and, when measured, distance between two consecutive recorded visits for the same task on one vehicle.

**Work item**:
One task described within a maintenance visit, with an optional amount. Its amount never adds to the visit total.

**Maintenance schedule**:
A recurring rule for when work is due, based on elapsed time, distance traveled or the first threshold reached.

**Actual completion**:
Counting the next target of a schedule from the day and reading of the work itself. Early work brings the next target forward.

**Fixed recurrence**:
Counting the next target of a schedule from the last target, whenever the work was done. It suits renewals.
_Avoid_: Recurring date

**Pending distance**:
The distance of a schedule while nobody has noted the reading it counts from. It raises no warning and no other reading replaces it.

**Pause**:
To stop a schedule from warning until its owner resumes it. The next date and distance stay.
_Avoid_: Snooze, archive

**Reminder occurrence**:
One instance of work or payment becoming due under a schedule. Several records can refer to the same occurrence, but it can be completed only once. The next one follows from it.

**Care cue**:
The most urgent work of a vehicle or garage, shown on Home or in the vehicle selector and leading to Care. Paused and snoozed work never appears in one.
_Avoid_: Alert, notification

**Message**:
A notification through ntfy that work became due soon, due or overdue, or that an odometer has gone unread. Each person turns messages on for themselves.
_Avoid_: Alert, push

**Topic**:
The private name under which an ntfy server passes on one person's messages. Whoever knows it can read them.
_Avoid_: Channel

**Count on Care**:
How many things need attention, shown on Care in the navigation. Snoozed and paused work is left out.
_Avoid_: Badge, unread count

**Odometer prompt**:
A question for a reading, every so many days, about vehicles without one in that time. It is off unless its owner chooses it and is not a reminder.
_Avoid_: Inactivity nudge

**Service gauge**:
A dial that shows how much of a schedule's interval is left. Only repeating work has one, because the interval is its maximum.

**Stale reading**:
A last odometer reading too old to tell reliably how much distance is left. Dates are unaffected.
_Avoid_: Stale edit

**Vehicle distance**:
The cumulative distance a vehicle has traveled across odometer replacements and rollovers. It is a minimum while a discontinuity is unresolved.
_Avoid_: Current odometer reading

**Trip**:
The vehicle distance between one counted reading and the next. It is never negative.

**Meter change**:
A replacement or rollover, noted on the first reading after it.
_Avoid_: Reset, correction

**Replacement**:
A different odometer in the same vehicle. The old one's last reading may be unknown.

**Rollover**:
An odometer passing its highest number and starting again at zero.

**Discontinuity**:
A place in a vehicle's readings where the distance is unknown: the odometer fell without a meter change, or a replacement lacks the old reading. Noting what happened resolves it.
_Avoid_: Negative trip

**Set-aside reading**:
A reading that contradicts the ones around it. It stays in the timeline and is not counted.
_Avoid_: Invalid reading, deleted reading

## Costs and efficiency

**Energy cost**:
Recorded spending on fuel and charging. For a plug-in hybrid the two costs share one distance denominator.

**Charging efficiency**:
Distance per recorded kWh for a battery electric vehicle over matching coverage. A plug-in hybrid’s odometer cannot distinguish electric travel from fuel use.

**Running cost**:
Energy cost plus the cost of maintenance, including repairs and upgrades.

**Total cost**:
Running cost plus standalone vehicle expenses for the period. Vehicle purchase and sale amounts are excluded.

**Full-tank interval**:
The distance and fuel recorded between two full tanks with no missed fill-up. Fuel includes partial fills and the closing fill. The opening tank contributes its reading only. Stats assigns the interval to the closing date.

**Mixed grades**:
A full-tank interval whose counted purchases have different fuel grades. Its distance cannot be assigned to any single grade.
