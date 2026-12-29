# Odometrix engineering architecture

## Repository

Use a monorepo with coordinated releases. Keep Django in `backend/`, Flutter in `frontend/`, the generated schema in `contracts/openapi.yaml`, deployment settings in `deploy/`, utilities in `tools/`, synthetic legacy sources in `fixtures/` and Compose at the root. The original application stays on `legacy-lubelogger` at `b515838bf084d5c26a759b1d33ed476df6d93db8`. The independent main history starts with the design baseline.

## Flutter

Organize by feature under `lib/features/` with auth, garage, vehicles, dashboard, history, capture, care, statistics and settings. Add presentation, data and domain layers where they serve the feature. Keep routing, bootstrap and theming in `app/` and shared API, local persistence, sync and localization in `core/`. Use Riverpod for reactive state and dependencies. Separate persisted data, application state and temporary UI state.

Keep an internal design system for [Signal orange](mobile-experience.md). Define light and dark tokens for type, colors, spacing, radii, elevation and motion. Share gauges, odometers, metric displays, charts, status indicators, selectors, timeline rows, numeric inputs, attachment controls and adaptive navigation. Use custom painters for instruments.

Records live in Drift with SQLite on the browser's private file system, one database per account, as [ADR 16](adr/0016-browser-storage.md) explains. Use them only through `LocalStore` in `lib/core/storage/`. It returns from a save once storage has it, and replaces the connection after any failed write. After changing a table, raise the schema version, write a migration and run `dart run build_runner build`. Target native SQLite later.

Attachment bytes are files of their own beside that database, as [ADR 20](adr/0020-private-attachments.md) explains. Use them only through `AttachmentStore` in `lib/core/storage/`. It saves a reading and its files together or not at all, clears cached copies when storage is full, keeps them within `cacheBudgetProvider` and never deletes a pending file to make room. `FileStore` underneath reads back every file it writes. A form for another kind of record should show `FileRow` and `AddFiles`, pass its files to the store with the record, and register them in `unsavedFilesProvider` so that they can be opened before they are saved. `AttachedFiles` is the list for anything already saved.

`SyncEngine` in `lib/core/sync/` sends waiting records oldest first, each with the `client_id` from its first save, and counts one as synced only after a complete answer naming that ID. `SyncController` decides when: at start, on resume, after a save, when the browser is back online, on request and at growing intervals after a failure. A refused record stays on the device with its reason and does not hold up the others. Fetching never touches a waiting record. Files follow after all records, each only once the server has the record it belongs to.

Candidate packages include flutter_riverpod, go_router, drift, dio, freezed, json_serializable, intl, Flutter localization, fl_chart, flutter_svg, image_picker, file_picker and uuid. Validate compatible versions during implementation.

Keep user-visible text in `frontend/lib/core/l10n/arb/`, in English and Indonesian, and run `tools/l10n.sh` after changing it. Write amounts and measurements through `Formats`, which takes exact decimals in kilometres, litres and kilowatt-hours. Gallons are US gallons. A rate without distance or fuel is missing, never zero.

Ask for [recent proof](access.md#recent-proof) through `withRecentProof` for an action on a page, or put `ConfirmIdentity` in a sheet that already asks something. Never check the clock in the app. The server decides.

Pages that belong to one address sit in the shell. Full-screen forms cover it and open through `openForm`, so Back and Close return to the page they came from. A form for a new record opens over any page, at that page's address plus its own segment, such as `/history/odometer`. An unfinished vehicle form stays in memory until it is saved, started over or the owner signs out. It does not survive a reload. Reach the browser itself only through `lib/app/platform/`.

`frontend/web/sw.js` keeps the app shell for offline launches. `tools/build-web.sh` gives it the build id and the file list after renaming the renderer directory. It keeps one build at a time and only the renderer the browser uses, never API answers. Pages come from the server first, so a new release appears at the next online launch. Paths under `/api/`, `/admin/` and `/auth/`, and `/signed-out`, always go to the server. `/auth/recovery` is the app itself, sent by Django under that prefix so that no recovery link reaches the service worker. Add any other server-rendered path to `SERVER_PAGE` there.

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
| notifications | Preferences and delivery |
| sync | Authorized changes, versions and retry protection |
| operations | Background jobs, backups, restoration, health checks and masked configuration |

Use explicit domain services for cross-model operations. Save maintenance details, work items, supplied readings, reminder completion, schedule advancement and resulting sync changes atomically. Keep transport validation in serializers and views. Avoid hidden business workflows in Django signals.

Vehicle photos live under `MEDIA_ROOT`, with names the server chooses. No URL maps to that directory. The photo endpoint checks garage membership on every request and tells browsers to ask again before showing a stored copy. An upload is decoded, limited to 1600 pixels and encoded again as JPEG, which removes its location and other metadata. The uploaded file itself is not kept. Attachments do not use this step.

Attachments live under the same root in `garages/<garage>/attachments/`, again with names the server chooses. `apps/attachments/files.py` decides by content whether an upload is a PDF or a photo and ignores what it claims to be. A PDF is stored unchanged. A photo is encoded again with at most 8 million pixels and full color detail, which removes its metadata and keeps print legible. Uploads are limited to 15 MB. The content endpoint checks garage membership on every request, forbids browsers to keep the answer and offers every file as a download, so that no uploaded file ever opens as a page of this site. An upload is confirmed only after the file has reached the disk. A crash just before the commit can leave a file without a row, which no address serves.

Permanent deletion removes the vehicle in one transaction, and its photo and attachments from the disk after the commit. Whatever later belongs to a vehicle has to join `delete_vehicle` in `apps/vehicles/services.py`.

Creating a vehicle accepts a `submission_id` chosen by the client. Repeating a request whose answer was lost returns the same vehicle.

Creating a record requires a `client_id`. The first request answers 201 and a repeat 200 with the same record, even if the vehicle was archived in between. The same ID with different content gets 409 and changes nothing. A reading keeps the number and unit that were entered beside kilometres to one decimal. Python and Dart both check that conversion against `fixtures/calculations/odometer_km.json`. The record list is not paginated yet. The attachment list is not paginated either.

An attachment is known by the `client_id` its device chose, which is part of its address. Sending the same file again gets the same answer, another file under that ID 409, and a removed ID 410. The list also names every removed ID. Files of a record with `deleted_at` are out of reach, but whatever deletes records has to remove them with `remove_attachment`. The change feed in [#13](https://github.com/bittamer/lubelog/issues/13) should replace fetching it whole.

Use a supported Django LTS with DRF, drf-spectacular, psycopg, boto3 and Pillow. Use uv, pytest, pytest-django, Ruff, mypy and django-stubs. Confirm Python, PostgreSQL and package versions before implementation.

## Data and contracts

Use a common record containing identity, vehicle, timestamp, description, applicable cost, author and sync metadata. Link typed energy, maintenance, expense, reading and note details with relational constraints. Distinguish fuel and charging fields. Maintenance can own several work items.

Use PostgreSQL NUMERIC, Python Decimal and exact decimal strings over JSON. Use decimal arithmetic in Dart for precision-sensitive operations. Preserve original quantities, explicit units and currency codes. Test rounding across runtimes.

Publish a versioned REST API under `/api/v1/` for auth, garages, vehicles, records, schedules, reminders, analytics, attachments, notifications, sync and system operations. Use consistent errors, explicit filters and cursor pagination. Generate the Flutter client from OpenAPI.

## Offline and analytics

Use an authorized incremental change feed with acknowledged server cursors, tombstones for deletions, stable client submission IDs and version checks for edits. Support full resync while preserving pending work. Start with foreground, post-mutation, reconnect and periodic polling. See [offline behavior](offline.md).

Compute interactive metrics locally. Use Django for authoritative exports and reports. Run common [analytics](analytics.md) fixtures against Dart and Python for partial and missed fills, corrected readings, purchases and sales, mixed powertrains, expense categories, interpolation, rounding and missing measurements.
