# Odometrix engineering architecture

## Repository

Use a monorepo with coordinated releases. Keep Django in `backend/`, Flutter in `frontend/`, the generated schema in `contracts/openapi.yaml`, deployment settings in `deploy/`, utilities in `tools/`, synthetic legacy sources in `fixtures/` and Compose at the root. `backend/apps/legacy/` reads LubeLogger installations, as [ADR 40](adr/0040-read-legacy-sources-directly.md) explains, and imports their vehicles [once](adr/0044-import-vehicles-once.md). The original application stays on `legacy-lubelogger` at `b515838bf084d5c26a759b1d33ed476df6d93db8`. The independent main history starts with the design baseline.

## Flutter

Organize by feature under `lib/features/` with auth, garage, vehicles, dashboard, history, capture, care, statistics and settings. Add presentation, data and domain layers where they serve the feature. Keep routing, bootstrap and theming in `app/` and shared API, local persistence, sync and localization in `core/`. Use Riverpod for reactive state and dependencies. Separate persisted data, application state and temporary UI state.

Keep an internal design system for [Signal orange](mobile-experience.md). Define light and dark tokens for type, colors, spacing, radii, elevation and motion. Share gauges, odometers, metric displays, charts, status indicators, selectors, timeline rows, numeric inputs, attachment controls and adaptive navigation. Use custom painters for instruments.

Records live in Drift with SQLite on the browser's private file system, one database per account, as [ADR 16](adr/0016-browser-storage.md) explains. Use them only through `LocalStore` in `lib/core/storage/`. It returns from a save once storage has it, and replaces the connection after any failed write. Just after a reload the previous page can still hold the file, so it waits up to two seconds before it reports that storage cannot be opened. After changing a table, raise the schema version, write a migration and run `dart run build_runner build`. Name any new import of `local_database.dart` in `build.yaml` too, or the generated file comes out empty. Target native SQLite later.

Attachment bytes are files of their own beside that database, as [ADR 20](adr/0020-private-attachments.md) explains. Use them only through `AttachmentStore` in `lib/core/storage/`. It saves a record and its files together or not at all, clears cached copies when storage is full, keeps them within `cacheBudgetProvider` and never deletes a pending file to make room. `FileStore` underneath reads back every file it writes. A form for another kind of record should show `FileRow` and `AddFiles`, pass its files to the store with the record, and register them in `unsavedFilesProvider` so that they can be opened before they are saved. `AttachedFiles` is the list for anything already saved.

Use `AttachmentStore.clearCopies` for device cleanup so attachment bytes and database references follow [ADR 29](adr/0029-device-cleanup.md). Only known replaceable metadata keys are removed automatically. The [pending export](offline.md#pending-export-format) stays in the browser. It requires no API or database migration.

`SyncEngine` in `lib/core/sync/` sends waiting records oldest first, each with the `client_id` from its first save, and counts one as synced only after a complete answer naming that ID. `SyncController` decides when: at start, on resume, after a save, when the browser is back online, on request, every minute in the foreground and at growing intervals after a failure. A refused record stays on the device with its reason and field errors (`last_error_fields`) and does not hold up the others. Fetching never touches a waiting record. Files follow after all records, each only once the server has the record it belongs to. `/attention` opens **Needs attention** from sync status to resolve refused records and files, stale edits and likely duplicates without silently merging or dropping files ([ADR 32](adr/0032-conflict-resolution.md)). `kept_pair:` acknowledgements stay out of pending sign-out counts and exports, survive cache clearing and clear on completed logout.

Candidate packages include flutter_riverpod, go_router, drift, dio, freezed, json_serializable, intl, Flutter localization, fl_chart, flutter_svg, image_picker, file_picker and uuid. Validate compatible versions during implementation.

Copies of what the server has sit beside the records in `LocalStore`, as [ADR 18](adr/0018-offline-garage-copies.md) explains. The garage and vehicle providers start with their copy and fetch only without one. `SyncController` then brings everything up to date in one pass: the session, waiting records, the garage, its vehicles, the counts and the records of active vehicles. Failing to keep or read a copy counts as not having it. Before showing something as empty, ask `historyCompleteProvider`, or check that the vehicle list has a value. Keep choices that belong to a person under `own(account, name)` in the browser's preferences.

Keep user-visible text in `frontend/lib/core/l10n/arb/`, in English and Indonesian, and run `tools/l10n.sh` after changing it. Write amounts and measurements through `Formats`, which takes exact decimals in kilometres, litres and kilowatt-hours. Gallons are US gallons. A rate without distance or fuel is missing, never zero.

Ask for [recent proof](access.md#recent-proof) through `withRecentProof` for an action on a page, or put `ConfirmIdentity` in a sheet that already asks something. Never check the clock in the app. The server decides.

Pages that belong to one address sit in the shell. Full-screen forms cover it and open through `openForm`, so Back and Close return to the page they came from. A form for a new record opens over any page, at that page's address plus its own segment, such as `/history/odometer`. An unfinished vehicle form stays in memory until it is saved, started over or the owner signs out. It does not survive a reload. Reach the browser itself only through `lib/app/platform/`.

`frontend/web/sw.js` keeps the app shell for offline launches. `tools/build-web.sh` gives it the build id and the file list after renaming the renderer directory. It keeps one build at a time and only the renderer the browser uses, never API answers. Pages come from the server first, so a new release appears at the next online launch. Paths under `/api/`, `/admin/`, `/auth/` and `/print/`, and `/signed-out`, always go to the server. The administration and the printable history are server-rendered, in `backend/templates/` and `backend/static/`, and nothing of them is kept. `/auth/recovery` is the app itself, sent by Django under that prefix so that no recovery link reaches the service worker. Add any other server-rendered path to `SERVER_PAGE` there.

## Django

One modular monolith and PostgreSQL database. Organize Django configuration in `backend/config/`, tests in `backend/tests/` and modules in `backend/apps/`.

| Module | Responsibility |
| --- | --- |
| accounts | Authentication, identities and sessions |
| garages | Membership, access and invitations |
| vehicles | Profiles, ownership, specifications and reading history |
| records | Common timeline and type-specific entries |
| care | Schedules, occurrences, reminders and plans |
| analytics | Reports, exports and calculations |
| attachments | Private media storage and access |
| notifications | [Preferences and delivery](adr/0039-notifications.md) |
| sync | Authorized changes, versions and retry protection |
| operations | Background jobs, backups, restoration, health checks, masked configuration, installation settings and their [administration](access.md#installation-administration) |

Use explicit domain services for cross-model operations. Save maintenance details, work items, supplied readings, reminder completion, schedule advancement and resulting sync changes atomically. Keep transport validation in serializers and views. Avoid hidden business workflows in Django signals.

Vehicle photos live under `MEDIA_ROOT`, with names the server chooses. No URL maps to that directory. The photo endpoint checks garage membership on every request and tells browsers to ask again before showing a stored copy. With `size=thumbnail` it answers with a copy of at most 640 pixels, made on request. An upload within the installation's limit is decoded, limited to 1600 pixels and encoded again as JPEG, which removes its location and other metadata. The uploaded file itself is not kept. Attachments do not use this step.

Attachments live under the same root in `garages/<garage>/attachments/`, again with names the server chooses. `apps/attachments/files.py` decides by content whether an upload is a PDF or a photo and ignores what it claims to be. A PDF is stored unchanged. A photo is encoded again with at most 8 million pixels and full color detail, which removes its metadata and keeps print legible. Uploads follow the installation's limit (15 MB by default). The content endpoint checks garage membership on every request, forbids browsers to keep the answer and offers every file as a download, so that no uploaded file ever opens as a page of this site. An upload is confirmed only after the file has reached the disk. A crash just before the commit can leave a file without a row, which no address serves.

[Complete backups](adr/0042-complete-archives.md) find private files through every `FileField` in the models, so a new one needs no change there. They rely on three habits: a file's name is chosen once and never used for other contents, the file reaches the disk before the commit that names it, and it is deleted only after the commit that forgets it. `apps/operations/backups.py` makes, checks and restores archives, `media.py` handles their files, and `schedule.py` the worker's own backups and retention. Sort every new deployment setting into `PUBLIC` or `SECRETS` in `configuration.py`.

Permanent deletion removes the vehicle in one transaction, and its photo and attachments from the disk after the commit. Whatever later belongs to a vehicle has to join `delete_vehicle` in `apps/vehicles/services.py`.

Creating a vehicle accepts a `submission_id` chosen by the client. Repeating a request whose answer was lost returns the same vehicle.

[Corrections](adr/0028-record-corrections.md) use `PUT /garages/{garage}/records/{record_id}/?version={version}` with the server ID and one complete creation payload keyed by the original record type. Deletion uses `DELETE` at the same URL. A successful PUT returns the next version and DELETE returns 204. A stale version returns 409 with `stale_record`. Viewers cannot write. Missing records and inaccessible garages return 404. A current writer repeating the exact DELETE against a tombstone receives 204 again for [Undo](adr/0031-undo-capture.md). Other requests against deleted records return 404.

Creating a record requires a `client_id`. The first request answers 201 and a repeat 200 with the same record, even if the vehicle was archived in between. The same ID with different content gets 409 and changes nothing. A reading keeps the number and unit that were entered beside kilometres to one decimal. Python and Dart both check that conversion against `fixtures/calculations/odometer_km.json`. A reading may also say that the odometer was replaced or rolled over, and where it stopped before.

`POST /garages/{garage}/records/maintenance/` takes the common record fields, a `maintenance` object with a category, optional workshop, tags and ordered items, and an optional `reading` with entered value and unit. [ADR 24](adr/0024-maintenance-amounts.md) explains when to send currency and how to count the visit. Receipts use the record's client ID like other attachments.

[Vehicle distance](adr/0019-vehicle-distance.md) is computed from readings and never stored. `apps/records/distance.py` and `lib/features/history/domain/vehicle_distance.dart` do the same work in exact kilometres and round only for display. Change them together, starting with `fixtures/calculations/vehicle_distance.json`, which both test suites read. `GET /garages/{garage}/vehicles/{vehicle}/distance/` gives the server's result with every trip and flag.

[Period distance analytics](adr/0033-period-distance-analytics.md) build on vehicle distance in `apps/analytics/periods.py`, `apps/analytics/distance.py`, `lib/features/statistics/domain/stats_period.dart` and `lib/features/statistics/domain/period_distance.dart`. Both sides validate every case in `fixtures/calculations/period_distance.json`. `GET /api/v1/garages/{garage}/analytics/distance/` serves authoritative period totals, coverage dates, adaptive chart buckets, per-vehicle breakdowns and traceable source readings (including flanking boundary readings).

[Fuel analytics](adr/0035-fuel-intervals.md) use the same period filters at `GET /api/v1/garages/{garage}/analytics/fuel/`. The Django report in `apps/analytics/fuel.py` and the local calculation in `lib/features/statistics/domain/fuel_economy.dart` use vehicle distance and the same [fixtures](../fixtures/calculations/fuel_economy.json).

[Standalone expenses](adr/0025-standalone-expenses.md) use `POST /garages/{garage}/records/expenses/`. Send `total_amount` as a nonnegative decimal string with up to fourteen whole digits and three decimal places, `currency` as the garage code and `expense` with `category` and an optional `label`. Optional `reading` takes `entered_value` and `entered_unit`. A stale currency returns 409 with `currency_mismatch`. The first accepted payment locks the garage currency in the same transaction.

[Reminders](adr/0036-reminders.md) live at `/garages/{garage}/reminders/`. GET lists what is not done for active vehicles. POST takes a `client_id`, `vehicle_id`, `title` and optional `notes`, `due_date` and `due_odometer`. PUT and DELETE on one reminder, and POST to its `snooze/` and `complete/`, need `?version=` and answer 409 with `stale_reminder` if it changed. No call creates a record. Completing twice gives the same answer. `warn_days` and `warn_distance` replace the automatic warning.

[Schedules](adr/0037-maintenance-schedules.md) are reminders with a `repeat`: `every` and `period`, a `distance`, or both, and `fixed`. Send `last_done` with a `date`, the moment `at` and an optional `odometer` to let the server count the next target, or send `due_date` and `due_odometer` for a known one. PUT replaces everything, so leaving out `repeat` makes the work happen once. POST to `pause/` takes `paused`. A schedule can't be marked done. `apps/care/recurrence.py` and `recurrence.dart` work out the next target, `apps/care/due.py` and `due.dart` the status. Change each pair together, starting with `fixtures/calculations/schedule_next.json` and `fixtures/calculations/reminder_due.json`, which both test suites read. A reminder with a `payment` (`category`, `label` and an optional `total_amount` with `currency`) is something to pay. Without `fixed`, insurance and registration count from when they were due. On the server `due_of` takes a saved reminder, the owner's calendar day and the result of `vehicle_distance`. It ignores pausing, snoozing and archiving, so `apps/notifications/delivery.py` checks those first.

[Completion](adr/0038-completion-by-record.md) belongs to the record. Creating or correcting a visit or an expense takes `completes` with the owner's calendar day `done_on` and up to 20 `reminder_ids`. The record then answers with `completes.reminders`, each with an `outcome` of `completed`, `already_done` or `gone`. `apps/care/completion.py` closes the occurrences, adds the next ones and follows corrections and removals in the same transaction. Whatever else creates or changes a record that can complete something has to call it. `completion.dart` works out the same for Care and the forms. Change both together, starting with `fixtures/calculations/completion_next.json`. Read what is left to do from `careProvider` or `toDoProvider`. `reminderListProvider` is only the server's last answer.

[Notifications](adr/0039-notifications.md) belong to the account. GET and PATCH `/notifications/preferences/` read and change `count_in_app`, `all_vehicles`, `vehicle_ids`, `odometer_days` and `ntfy_enabled`, along with the `language` and `time_zone` for messages. PATCH keeps what it doesn't name, and null turns the odometer prompt off. Turning ntfy on where the installation has none gets 409 with `ntfy_unavailable`. POST to `/notifications/topic/` replaces the private topic. The `notify` job works out every five minutes what to send and stores only what has been told, so completing, snoozing or deleting needs no call to cancel anything. `apps/notifications/prompts.py` and `odometer_prompt.dart` decide when to ask for a reading. Change both together, starting with `fixtures/calculations/odometer_prompt.json`. Test delivery only against `tests/fake_ntfy.py`.

[Exports](adr/0043-exports.md) are `GET /garages/{garage}/exports/history/` and `GET /garages/{garage}/exports/stats/`, both `text/csv`. History takes `vehicle_id`, `search`, repeated `types`, `maintenance_categories`, `expense_categories` and `tags`, `fuel_grade`, and the days `start` and `end`. Stats takes the filters of the other analytics with `dataset` (`costs`, `energy`, `distance` or `maintenance`), `content` (`records` or `results`), `distance_unit` and `volume_unit`. Both take `time_zone` and `language`. Without a match only the headings remain. `/print/garages/{garage}/history/` answers a signed-in browser with the same records as a page and also takes `theme`. Without a session it leads to sign-in.

An attachment is known by the `client_id` its device chose, which is part of its address. Sending the same file again gets the same answer, another file under that ID 409, and a removed ID 410. The list also names every removed ID. Files of a record with `deleted_at` are out of reach, but whatever deletes records has to remove them with `remove_attachment`.

The record list and attachment list are not paginated yet. `active_only` leaves out archived vehicles, `vehicle_id` asks for one, and `records/summary/` counts records by vehicle and month in the time zone it is given. For ordinary sync use `GET /garages/{garage}/changes/` instead. Omit `cursor` initially, then send the last durably applied value. Pages cover 100 changes by default, up to 200 with `limit`. Follow `more` until caught up. Each page includes active records, `removed_records` by client ID, attachment metadata and removed IDs under `files`, `vehicles_changed` for profile refresh and `reminders_changed` for fetching the reminders again. A 410 with `cursor_expired` triggers [atomic history replacement](adr/0026-history-replacement.md). [ADR 21](adr/0021-garage-changes.md) explains commit ordering, recovery and the obligations of new record types.

Use a supported Django LTS with DRF, drf-spectacular, psycopg, boto3 and Pillow. Use uv, pytest, pytest-django, Ruff, mypy and django-stubs. Confirm Python, PostgreSQL and package versions before implementation.

## Data and contracts

Use a common record containing identity, vehicle, timestamp, description, applicable cost, author and sync metadata. Link typed energy, maintenance, expense, reading and note details with relational constraints. Distinguish fuel and charging fields. Maintenance can own several work items.

Post charging sessions to `/api/v1/garages/{garage_id}/records/charging/`. The nested `charging` detail holds location, energy in kWh, optional power in kW and session measurements. An optional nested `reading` carries the entered value and unit. Both share one client ID and one timeline record. A known or calculated `total_amount` requires the garage currency. See [charging tariffs](adr/0023-charging-tariffs.md) and the [shared examples](../fixtures/calculations/charging.json).

Use PostgreSQL NUMERIC, Python Decimal and exact decimal strings over JSON. Use decimal arithmetic in Dart for precision-sensitive operations. Preserve original quantities, explicit units and currency codes. Test rounding across runtimes.

Publish a versioned REST API under `/api/v1/` for auth, garages, vehicles, records, schedules, reminders, analytics, attachments, notifications, sync and system operations. Use consistent errors, explicit filters and cursor pagination. Generate the Flutter client from OpenAPI.

## Offline and analytics

Use an authorized incremental change feed with acknowledged server cursors, tombstones for deletions, stable client submission IDs and version checks for edits. Support full resync while preserving pending work. Start with foreground, post-mutation, reconnect and periodic polling. See [offline behavior](offline.md).

Compute interactive metrics locally. Use Django for authoritative exports and reports. Run common [analytics](analytics.md) fixtures against Dart and Python for partial and missed fills, corrected readings, purchases and sales, mixed powertrains, expense categories, interpolation, rounding and missing measurements.
