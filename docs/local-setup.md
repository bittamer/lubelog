# Run Odometrix locally

You need Docker with Compose 2.24 or newer. The first build downloads the pinned Flutter SDK and takes several minutes. The image stays on this computer. Compose never pulls or pushes it.

## Start

```sh
tools/init-env.sh           # writes .env with fresh secrets, never overwrites one
docker compose build
docker compose up --detach --wait
```

Before the first start, open `.env` and check two settings:

- `ODX_PUBLIC_ORIGIN` is the exact address people open. It must use HTTPS unless the host is `localhost`. Every other host name is refused.
- `ODX_AUTH_MODE` is `local`, `hybrid` or `oidc`. The last two need a provider, as the [Pocket ID guide](pocket-id.md) explains.

Vehicle photos and attachments are kept in the `media` volume and scheduled backups in the `backups` volume. `ODX_MEDIA_ROOT` and `ODX_BACKUP_ROOT` move them when Django runs outside Docker, where the defaults are `backend/media/` and `backend/backups/`. Only signed-in members of a garage can load its photos and files.

The web process migrates the database, then serves the app and its API at `ODX_PUBLIC_ORIGIN`, by default <http://localhost:8080>. The worker then starts from the same image and runs scheduled jobs. Neither it nor PostgreSQL has a published port or a route to the internet, unless you [send messages with ntfy](#send-messages-with-ntfy) or [copy backups elsewhere](#copy-backups-elsewhere).

## Install on a phone

Open the app in Chrome on Android or Safari on iOS and add it to the home screen. Browsers allow this only over HTTPS or on `localhost`. After one complete visit it also opens without a connection, with the vehicles and history from its last sync. Readings saved meanwhile wait on the phone and go out once it reaches the server. [Offline use](offline.md#device-access) lists what is kept and [what a browser may delete](offline.md#what-a-browser-may-delete).

Records are kept in the browser's private storage. A browser without it, or a proxy that changes the isolation headers, can't save records, and the form says so.

Language, units and appearance are kept for each account in each browser. Account settings come later.

## Create the first administrator

No sign-up page or endpoint exists in any mode, and no setting opens one. Create the first account with an operator command:

```sh
docker compose exec web python manage.py bootstrap_admin --username owner --display-name "Your name"
```

It asks for the password twice. Passwords need at least 12 characters. For unattended setup, send the password through standard input instead, so it stays out of process lists and shell history:

```sh
docker compose exec -T web python manage.py bootstrap_admin --username owner --password-stdin < password-file
```

`ODX_BOOTSTRAP_USERNAME` and `ODX_BOOTSTRAP_PASSWORD` also work when set for that one command. Keep them out of `.env`.

The command runs once. If any administrator exists, it changes nothing and exits with an error. Add `--if-missing` to make repeated setup scripts succeed instead. It never promotes or edits an existing account.

An administrator runs the installation. That role gives no access to another person's vehicles. The command also creates the administrator's own personal garage. Every other account receives one at its first sign-in.

## Administer the installation

Open **Settings > Administration** in the app, or `/admin/` at your `ODX_PUBLIC_ORIGIN`. Only administrators get in, through the usual sign-in. Changes ask again who you are when the last proof is older than 10 minutes.

| Setting | Default | Takes effect |
| --- | --- | --- |
| New accounts | Whoever the identity provider lets in | At the next first sign-in. In `local` mode only administrators create accounts. |
| Days of offline access | 30 | At each device's next contact with the server, and never longer than its session. |
| Default language | Each person's device | At the next start of the app, in browsers where nobody chose a language |
| Largest upload | 15 MB | At once. The reverse proxy has to accept slightly more. |
| ntfy | Off | At once for whoever turns messages on. See [below](#send-messages-with-ntfy). |
| Backup schedule and retention | Off, 7 | Within seconds. The first backup starts as soon as a schedule is chosen. See [below](#on-a-schedule). |

Under **Users** you add accounts, turn them off and choose administrators. For somebody at the identity provider, enter their user ID there. For anybody else choose a starting password, and ask them to change it at once under **Settings > Sessions and security**, because you know it until then.

The pages never show garages, vehicles, records or files. For the same reason they can't reset a password or link an identity of an existing account, which would let an administrator sign in as its owner. Use `changepassword` or `identity link` [on the server](#recover-access). If no administrator can get in, start there too.

## Send messages with ntfy

Owners can get a message through [ntfy](https://docs.ntfy.sh/) when work becomes due soon, due or overdue. Titles, dates, distances and vehicle names pass through the server you choose, so prefer one of your own.

1. Let the worker reach it. By default it reaches only PostgreSQL. Set `COMPOSE_FILE=compose.yaml:deploy/ntfy.yaml` in `.env`.
2. If the server needs an access token, set `ODX_NTFY_TOKEN` in `.env`. Every topic begins with `odometrix_`, so write access to `odometrix_*` is enough.
3. Run `docker compose up --detach --wait`.
4. Turn on **Offer ntfy notifications** at `/admin/` and enter the server's address. It must use HTTPS unless the host is `localhost`.

Each owner then turns messages on under **Settings > Notifications** and subscribes to the topic shown there in the ntfy app. Nobody gets messages without doing so. Turning ntfy off at `/admin/` stops everybody's at once.

If messages don't arrive, look for `notification.problem` in `docker compose logs worker`. It names the account's ID and the kind of failure, such as `HTTP 403` for a token without access.

## Sign-in modes

| Mode | Passwords | First administrator |
| --- | --- | --- |
| `local` | Accepted | `bootstrap_admin` asks for a password. |
| `hybrid` | Accepted, beside one OIDC provider | The same as `local`. Add `--oidc-subject` to open it through the provider too. |
| `oidc` | Refused | `bootstrap_admin --oidc-subject` creates the account without a password and refuses one if supplied. |

Set up the provider with the [Pocket ID guide](pocket-id.md). To change mode, edit `.env` and run `docker compose up --detach --wait`. Moving to `oidc` ends every session that began with a password. Moving to `local` ends every session that began through the provider.

## Sessions

The browser holds an opaque HttpOnly cookie. Sessions live in PostgreSQL.

| Setting | Default | Meaning |
| --- | --- | --- |
| `ODX_SESSION_IDLE_DAYS` | 30 | A session ends after this many days without use. |
| `ODX_SESSION_ABSOLUTE_DAYS` | 180 | It ends after this many days in any case. |
| `ODX_SHARED_SESSION_IDLE_MINUTES` | 60 | The same without use, for a device marked as shared at sign-in and for a recovery link. |
| `ODX_SHARED_SESSION_ABSOLUTE_HOURS` | 12 | The same in any case, for those sessions. |
| `ODX_REAUTH_MINUTES` | 10 | How long a sign-in or confirmation counts as recent. |

A shorter limit also reaches sessions that are already open. **Settings > Sessions and security** lists where an account is signed in, signs out other devices and changes the password. Those changes, and deleting a vehicle for good, ask again who you are when the last proof is not recent.

The first start of a version with this list signs everybody out once.

## Recover access

These commands need a shell on the server. They work in every sign-in mode and while the identity provider is down.

| Situation | Command after `docker compose exec web python manage.py` |
| --- | --- |
| The provider is down, or an administrator lost their password | `recover_admin --username owner` |
| No administrator can be used | `recover_admin --temporary rescue --hours 4` |
| See accounts and what opens them | `identity list` |
| Somebody's provider account changed | `identity link --username sari --subject <user-id> --move` |
| Somebody forgot their password | `changepassword sari`, which signs them out everywhere |
| Stop a provider account from opening an account | `identity unlink --username sari --subject <user-id>` |
| A device was lost | `revoke_sessions --username sari` |
| Sign everybody out | `revoke_sessions --all` |

`recover_admin` prints a link. Open it within 15 minutes and choose **Use recovery link**. It works once and a new link replaces the old one. Whoever holds the link gets the account, so do not send it or keep it. Only its hash is stored. If the reverse proxy logs addresses, the link appears there, but it is worthless after use.

The session ends like one on a shared device. Within the first 10 minutes it can change a forgotten password, in the modes that have passwords. After that it needs a password, the provider or a new link for sensitive actions.

A temporary administrator has no password. Nothing opens it once its time is up, and its sessions end then too. Run the command again with the same name to renew it. The account and its empty garage stay in the list. It does not count as the first administrator, so `bootstrap_admin` still works beside it.

If an administrator has no password but the mode now needs one, set it with `docker compose exec web python manage.py changepassword owner`.

## Health and configuration

| Path under `/api/v1/` | Answers |
| --- | --- |
| `live/` | The web process responds. |
| `health/` | Web and PostgreSQL respond. The web container's health check uses it. |
| `ready/` | Web, PostgreSQL and a worker seen in the last minute. Returns 503 otherwise. |
| `installation/` | What administrators decided for every client: default language, days of offline access and upload limit. |
| `operations/config/` | Deployment settings, for signed-in administrators only. Secrets appear as the same fixed mask. |

`docker compose ps` shows the health of each container. `docker compose logs worker` shows each job. A failed job is tried three times, except `replicate`, which has its own pauses, and its last error stays in the `operations_backgroundjob` table. `clear_sessions` removes expired sessions and recovery links once a day, `clear_jobs` removes finished runs after two weeks, `notify` sends messages every five minutes, `back_up` makes [scheduled backups](#on-a-schedule), and `replicate` [copies them elsewhere](#copy-backups-elsewhere). A message that doesn't go out isn't a failed job. It is tried again by itself.

## Back up the installation

A complete backup is one archive with the database, every photo and attachment, and the deployment settings that are not secret. People can keep working while it is made.

```sh
docker compose exec worker python manage.py backup_installation --output /backups/2026-12-30.tar.gz
mkdir -p deploy/backups
(umask 077; docker compose exec -T worker cat /backups/2026-12-30.tar.gz > deploy/backups/2026-12-30.tar.gz)
```

The first command writes to the `backups` volume, which `docker compose down --volumes` deletes. The last one makes a copy outside Docker. Git and the image build ignore `deploy/backups/`. Keep another copy on a different machine, or let the worker [copy backups elsewhere](#copy-backups-elsewhere).

The archive appears under its name only after it was read back in full. If a file is unreadable or the disk would fill up, the command fails and leaves nothing behind. If photos or attachments were lost earlier, it says how many, and the manifest lists them.

**Keep a copy of `.env` separately**, and of `deploy/backup.env` and `.s3_secrets` if you use them. The archive holds no deployment secrets, only the names of those you need. It does hold password hashes, sessions with their ID tokens and personal data, so treat it as private.

### On a schedule

Choose **Daily** or **Weekly** and how many to keep under **Backups** at `/admin/`. The worker makes the first backup at once and the next a day or a week after that one finished. They are named `odometrix-scheduled-<UTC time>.tar.gz` in the `backups` volume:

```sh
docker compose exec worker ls -l /backups
```

After each new backup the worker deletes the oldest scheduled ones over the limit. It never deletes archives with other names, so remove those you made by hand yourself. If files were lost, it also keeps the latest scheduled backup that still has them all. It verifies that copy before pruning older ones. If verification fails, it preserves the uncertain copy and checks the next one. Check disk space and the worker logs for `backup.unverified_copy`.

The overview at `/admin/` shows whether `back_up` succeeded. A failed backup is tried three times, then again the next day, and deletes nothing. `docker compose logs worker` says why it failed.

### Copy backups elsewhere

The worker can copy every scheduled backup to IDrive e2 or another S3-compatible service.

1. Create a private bucket and an access key limited to it. The key needs to list the bucket, read and write objects, and list and abort multipart uploads. It needs no permission to delete objects.
2. Copy `deploy/backup.env.example` to `deploy/backup.env` and fill it in. The endpoint begins with `https://`. Give each installation a prefix of its own.
3. Put `AWS_ACCESS_KEY_ID=` and `AWS_SECRET_ACCESS_KEY=` with their values into `.s3_secrets` beside `compose.yaml`, and run `chmod 600 .s3_secrets deploy/backup.env`. Git and the image build ignore both files.
4. Set `COMPOSE_FILE=compose.yaml:deploy/replication.yaml` in `.env`, with any other files you use in between, and run `docker compose up --detach --wait`.

The worker starts with the newest backup, then copies the older scheduled ones it still has. It reads each copy back and compares every byte, so expect about as much download as upload. An interrupted copy goes on where it stopped. While the destination can't be reached, the worker tries again after a minute, then ever later, at least once an hour. Everything else goes on meanwhile, including new backups. If retention deletes a backup before its copy is complete, that backup is not copied, and the log has `backup.deleted_before_copy`.

The overview at `/admin/` shows under **Copied off this server** whether that works, how many backups are waiting and when the last copy was complete. `docker compose logs worker` says what is wrong, without naming the destination:

| In the log | Meaning |
| --- | --- |
| `Not set: …` | A setting is missing in one of the two files. |
| `EndpointConnectionError`, `ConnectTimeoutError` | Nobody answers at the endpoint. Check it, and the network. |
| `AccessDenied`, `SignatureDoesNotMatch`, `InvalidAccessKeyId`, `403` | The key is wrong or may not do this. |
| `NoSuchBucket` | The bucket does not exist in that region. |
| `backup.not_copied` | This one archive is damaged, or another archive has its name there. The others are copied. |

Backups made by hand stay here unless you say otherwise. The archive has to be in `/backups`. The command waits until the copy was read back, and if it fails you can run it again:

```sh
docker compose exec worker python manage.py replicate_backup --input /backups/2026-12-30.tar.gz
```

Repeating the command checks the remote copy again and replaces a missing copy. Use a new name if the local archive has changed.

Odometrix never deletes a copy, so remove old ones at the destination yourself. Don't use a rule there that deletes archives by age, because it would also delete the last ones after backups stopped. A rule that removes incomplete multipart uploads after a week is useful.

### Check an archive

```sh
docker compose exec worker python manage.py verify_backup --input /backups/2026-12-30.tar.gz
```

This compares every byte with the manifest and changes nothing. It also shows the version, the deployment settings of that time and the secrets you have to supply. It needs free space for the database part of the archive.

### The database alone

`backup_database --output <file>` still writes a smaller archive without photos, attachments and settings. After restoring one without the `media` volume, vehicles show a silhouette in place of a lost photo, and receipts are listed but cannot be opened, except on a device that kept a copy.

## Restore a backup

If a restore was interrupted while replacing originals, move the reported staging directory to safety before retrying. It can hold the only remaining copies.

A restore replaces the whole database and puts every photo and attachment of the backup back. It checks the archive first. If the archive is damaged, incomplete or does not restore cleanly, the current database and files stay as they were. An archive contains SQL, so restore only files you made yourself. The checksums find damage, not forgery.

```sh
docker compose stop web worker
docker compose run --rm --no-deps -T worker sh -c 'cat > /backups/restore.tar.gz' < deploy/backups/2026-12-30.tar.gz
docker compose run --rm --no-deps worker python manage.py restore_installation --input /backups/restore.tar.gz
docker compose up --detach --wait
```

If the database already has tables or the media volume has files, the command stops and asks for `--yes`. After losing the database, run `docker compose up --detach --wait db` first instead of stopping web and worker. Unpacking needs free space for all files once more.

Files that were added after the backup stay in the media volume, but nothing shows them any more. The command says how many there are. It also names deployment settings that differ from the backup. People may be unable to sign in under another mode or provider.

An older backup is migrated to the current version. One from a newer version is refused. To undo an upgrade, use [`tools/upgrade.py recover`](upgrade.md#go-back). `restore_installation` also takes archives made by `backup_database` and then leaves files alone. `restore_database` takes only those.

Sessions from the backup work again, including any that were signed out since. Run `revoke_sessions --all` to end them. A new `ODX_SECRET_KEY` ends them all. The backup schedule comes back as well.

### Recover from a copy

This needs nothing from the lost server except your copies of `.env`, `deploy/backup.env` and `.s3_secrets`. A new `.env` works too, but then everybody has to sign in again. Set up the new host as in [the steps above](#copy-backups-elsewhere), without starting it, then:

```sh
docker compose up --detach --wait db
docker compose run --rm --no-deps worker python manage.py fetch_backup --list
docker compose run --rm --no-deps worker python manage.py fetch_backup --latest --output /backups/fetched.tar.gz
docker compose run --rm --no-deps worker python manage.py restore_installation --input /backups/fetched.tar.gz
docker compose up --detach --wait
```

`--latest` takes the newest scheduled backup. Use `--name` for another one from the list. The download appears under its name only after every byte was checked. It never changes anything at the destination.

To try this while the first installation is still running, follow the next section and start only `web`. A second worker would make backups of its own and send them to the same prefix.

### Rehearse in isolation

Restore into a second installation with its own volumes and secrets. The live one is not involved.

```sh
tools/init-env.sh .env.rehearsal
sed -i 's|^ODX_PORT=.*|ODX_PORT=8090|; s|^ODX_PUBLIC_ORIGIN=.*|ODX_PUBLIC_ORIGIN=http://localhost:8090|' .env.rehearsal
rehearse() { docker compose --env-file .env.rehearsal --project-name odometrix-rehearsal "$@"; }
rehearse up --detach --wait db
rehearse run --rm --no-deps -T worker sh -c 'cat > /backups/restore.tar.gz' < deploy/backups/2026-12-30.tar.gz
rehearse run --rm --no-deps worker python manage.py restore_installation --input /backups/restore.tar.gz
rehearse up --detach --wait web
```

Sign in at <http://localhost:8090> in a private window and open a receipt. For accounts that sign in only through a provider, use [`recover_admin`](#recover-access). This starts no worker, so the copy sends no messages and makes no backups. Then remove it:

```sh
rehearse down --volumes
rm .env.rehearsal
```

### Rehearse with the real destination

`tools/rehearse-replication.sh` makes a synthetic installation, copies its backups, kills a copy halfway, cuts the connection, deletes the installation and recovers a second one from the destination alone. By default the destination is a disposable service on this computer. With your two files it is the real one:

```sh
tools/rehearse-replication.sh --destination deploy/backup.env .s3_secrets
```

It leaves the prefix in your file alone and uses a new one that begins with `odometrix-rehearsal-`, which it empties at the end. Only this needs a key that may delete objects. With one that may not, it reports an error at the end and you remove that prefix yourself. If the bucket keeps old versions, remove those too. It sends about 130 MB and fetches about 170 MB, never touches a running installation and prints neither the destination nor the key.

## Preview a move from LubeLogger

`preview_legacy` shows what an import from LubeLogger would do. It imports nothing and changes neither installation. [Migration](migration.md#preview) explains the report. Work on a copy of LubeLogger's `data` directory, or stop LubeLogger first. The files must be readable by other users, because the container runs as its own.

With LiteDB, the copy holds everything. Include `cartracker-log.db` if there is one, because it can hold the latest records.

```sh
docker compose run --rm --no-deps --volume "$PWD/lubelogger/data:/legacy:ro" worker \
  python manage.py preview_legacy --litedb /legacy/cartracker.db --media /legacy
```

LiteDB stores days as moments in UTC. If the old server ran in another time zone, add `--time-zone Asia/Jakarta` or whichever it was. The report warns if dates are not at midnight. PostgreSQL holds plain days, but name the zone there too. Records are placed at noon in it.

With PostgreSQL, make a dump with `pg_dump --no-owner --no-privileges` and load it into a database beside Odometrix. The worker has no route to other servers. The dump holds password hashes and tokens, so drop the database afterwards.

```sh
docker compose exec db createdb --username odometrix legacy
docker compose exec -T db psql --username odometrix --dbname legacy < lubelogger.sql
docker compose run --rm --no-deps --volume "$PWD/lubelogger/data:/legacy:ro" worker sh -c \
  'ODX_LEGACY_DATABASE="host=db dbname=legacy user=odometrix password=$ODX_DB_PASSWORD" \
  python manage.py preview_legacy --postgres --media /legacy'
docker compose exec db dropdb --username odometrix legacy
```

Then decide what it asks, and run it again until nothing is left. Each account must have signed in once, so that it has a garage.

```sh
  --user sari=sari.w budi=budi   # legacy username=account here
  --vehicle 1=sari.w             # for a vehicle that several people or nobody can open
  --class 1=car 2=motorcycle     # the source does not say
  --purchased 3=2022-08-17       # a day in the old server's format, or 3=unknown. --sold works alike
  --meter-replaced 2=2024-05-18  # first day of a new odometer, if LubeLogger adjusted the readings
  --distance-unit km             # or mi
  --fuel-unit litre              # or gallon, for US gallons
  --currency IDR                 # of all prices and costs, and of the garages
```

`--json` prints the whole report for scripts. It names people, vehicles and files, so treat it as private. The command exits with an error while something is undecided.

### Import

Make a [backup](#back-up-the-installation) first. Then run the same command with the same options and `import_legacy` in place of `preview_legacy`. For PostgreSQL, do so before dropping the `legacy` database. It adds all vehicles with their records, reminders, files and photos, or nothing, and never changes the source. The volume `media` needs room for a copy of every file. [Migration](migration.md#import) says what becomes of each value.

If it was interrupted or you are not sure that it finished, run it again. What is already here stays as it is, and only what is missing is added. For a second LubeLogger installation add `--installation` with a name, and keep that name when you repeat it.

Then compare the dates and distances under each vehicle with the reminders in LubeLogger. Nothing arrives as done, so delete in Care what no longer matters.

Keep the source. What has no counterpart here is only there until you archive it.

### Compare both and archive LubeLogger

Before you switch, run the same command with the same options once more, with `reconcile_legacy` and a name for the archive. For PostgreSQL, do so before dropping the `legacy` database.

```sh
docker compose run --rm --no-deps --volume "$PWD/lubelogger/data:/legacy:ro" worker \
  python manage.py reconcile_legacy --litedb /legacy/cartracker.db --media /legacy \
  --archive /backups/lubelogger.zip   # and the options of the import
```

It shows LubeLogger's figures beside those here and says why any of them differ. It ends with “You can switch”, or fails with what is left to settle. [Migration](migration.md#reconcile) explains the report. `--json` prints all of it, with every record number.

The archive holds the whole LubeLogger installation without passwords, tokens and keys. It needs about as much space as `images/` and `documents/`. Neither retention nor [replication](#copy-backups-elsewhere) touches it, so copy it out of the `backups` volume and keep it with your backups:

```sh
(umask 077; docker compose exec -T worker cat /backups/lubelogger.zip > deploy/backups/lubelogger.zip)
```

Look something up in it, or unpack it, at any time. Neither needs LubeLogger:

```sh
docker compose exec worker python manage.py read_legacy_archive --input /backups/lubelogger.zip
docker compose exec worker python manage.py read_legacy_archive --input /backups/lubelogger.zip --show supplyrecords --vehicle 1
docker compose exec worker python manage.py read_legacy_archive --input /backups/lubelogger.zip --extract /backups/lubelogger
```

Any program that opens ZIP files can do so too. It is private, as it names people and holds their receipts and notes.

## Upgrade

Build the new version under a name of its own and let `tools/upgrade.py` do the rest. It makes a recovery point elsewhere first and can go back to it. See the [upgrade guide](upgrade.md).

## Stop or start over

```sh
docker compose down             # keeps the database, photos and attachments
docker compose down --volumes   # deletes the database, every account, all photos, attachments and the backups volume
```

A new `ODX_DB_PASSWORD` in `.env` does not reach an existing database volume. Change the PostgreSQL role as well.

## Checks

Development also needs Flutter 3.50.2, [uv](https://docs.astral.sh/uv/) and the PostgreSQL client tools, version 17 or newer. All checks run on your computer.

| Command | Checks |
| --- | --- |
| `tools/check-backend.sh` | Ruff, mypy, and pytest against a disposable PostgreSQL |
| `tools/api.sh --check` | The OpenAPI schema is valid, and the committed schema and Dart client match Django |
| `tools/check-frontend.sh` | Dart formatting, translations, analysis, widget tests and goldens |
| `tools/e2e.sh` | Builds the image, starts a disposable installation, bootstraps it and drives it with a phone-sized Chromium. Then backs it up by hand and on a schedule, deletes it, restores it, compares every file and signs in again |
| `tools/check.sh` | All of the above |
| `tools/rehearse-proxy.sh` | Builds the image and rehearses the [reverse proxy](reverse-proxy.md) over HTTPS, including ways around it, a misconfigured proxy, outages and recovery |
| `tools/rehearse-replication.sh` | Builds the image and rehearses [copies of backups](#rehearse-with-the-real-destination) against a disposable S3 service over HTTPS, with an outage, a killed copy and recovery without the first installation |
| `tools/rehearse-upgrade.sh` | Builds the image and rehearses an [upgrade](upgrade.md#rehearse), refused checks, an outage, a broken migration and going back with the previous image and its backup |
| `tools/rehearse-pwa-upgrade.sh` | Builds an older release and this one, and rehearses an [upgrade under installed apps](upgrade.md#rehearse-installed-apps) that hold unsent records and photos |
| `tools/pocket-id.sh` | Builds the web app and signs in through a disposable Pocket ID, including refusals, confirming with a passkey, recovery during an outage and sign-out from its side |

`tools/legacy-fixtures.sh --check` is separate. It checks the LiteDB files among the [synthetic legacy sources](../fixtures/legacy/README.md), and the figures that LubeLogger's own code calculates from them. It needs the .NET SDK image.

After changing an endpoint, run `tools/api.sh` and commit `contracts/openapi.yaml` with the client. After changing text in `frontend/lib/core/l10n/arb/`, run `tools/l10n.sh` and commit the generated files. After changing a table in `frontend/lib/core/storage/local_database.dart`, run `dart run build_runner build` in `frontend/` and commit the generated file. After an intended visual change, run `flutter test --update-goldens` in `frontend/` and compare the images with the [sign-in](design/auth-signin.html), [app shell](design/app-shell.html), [sessions](design/sessions-security.html), [vehicles](design/vehicles.html), [odometer reading](design/capture-reading.html), [offline garage](design/offline-garage.html), [meter changes](design/meter-changes.html), [attachments](design/attachments.html), [Care](design/care.html), [notifications](design/notifications.html) and [export](design/export.html) mockups, and Home with the [Care cues](design/care-cues.html). The [administration](design/administration.html) and the printable page have mockups but no images to compare.

The web build downloads SQLite, Drift's worker and PDF.js once and checks them against `frontend/web-assets.sha256`. The app itself never loads anything from another host. Upgrade the first two together with `drift` and `sqlite3` in `pubspec.yaml`, as `tools/web-assets.sh` explains.

The browser test uses the image `odometrix:local`. To test two checkouts at once, give one another name with `ODX_IMAGE=odometrix:mine tools/e2e.sh`. This also works for `tools/rehearse-replication.sh`.

The browser test needs Chromium. Run `uv run --project backend --group e2e playwright install chromium` once, or set `CHROMIUM_PATH`. `ODX_BROWSER=firefox` or `webkit` with `-n 0 tools/e2e/test_engines.py` runs [one story in another engine](release-1.0.md#other-browsers), which stops and starts the web container.
