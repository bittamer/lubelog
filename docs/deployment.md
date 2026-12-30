# Odometrix deployment target

Use separate application and reverse proxy hosts. Nginx Proxy Manager handles public routing and TLS certificates. Keep installation-specific hostnames and routing details in private operator notes.

See the [local setup guide](local-setup.md) to build, start and bootstrap an installation. Use HTTPS for production browser access and localhost for development. Follow the [reverse proxy guide](reverse-proxy.md) to set up, check and repair this topology. `tools/rehearse-proxy.sh` rehearses it on one computer.

## Routing and services

Forward the single web and API origin from the proxy to the application host over Tailscale. The gate in `deploy/gate.yaml` admits only the trusted proxy, checks that it received HTTPS and removes all forwarded headers. Web then listens on localhost only. Keep PostgreSQL on the private application network.

Django sends every security and isolation header. Do not add Cross-Origin-Opener-Policy, Cross-Origin-Embedder-Policy or Content-Security-Policy at the proxy, because a duplicated opener policy turns off the isolation that offline storage needs. Forward the public Host header unchanged. Cookies and trusted origins follow ODX_PUBLIC_ORIGIN, so Django reads no forwarded headers. Let the proxy send HSTS.

Docker Compose runs three services, and the gate as a fourth where it is used. The web process serves Flutter, Django and authentication. A worker using the same image runs reminders, notification delivery and maintenance jobs with PostgreSQL-backed scheduling. PostgreSQL is the third service. Web and worker share one image. The worker joins only the private network, unless `deploy/ntfy.yaml` gives it a way out for [messages](local-setup.md#send-messages-with-ntfy) or `deploy/replication.yaml` for [copies of backups](local-setup.md#copy-backups-elsewhere). Use local persistent storage for the database, backups and authenticated media including vehicle photos, attachments and thumbnails. Use Django's storage abstraction for media. Vehicle photos and attachments are in the `media` volume, mounted at `/media` in web and worker. Let the proxy accept request bodies of at least 16 MB, or files near the default limit of 15 MB fail before they reach Django. Raise both together.

Configure the database, signing secret, hostname, proxy trust, OIDC, authentication mode and storage through deployment settings. Administrators manage registration, notifications, offline duration, locale, attachment limits, backups and users at `/admin/`, as [settings ownership](access.md#who-owns-which-setting) lists. Mask sensitive settings and keep secrets outside Flutter and the database. The proxy may limit `/admin/` to trusted networks. The app itself does not need it.

## Backup and recovery

Complete archives are made by hand or on a schedule, with retention, a check that needs no database, and restoration into the same or an isolated installation. The [local setup guide](local-setup.md#back-up-the-installation) has the commands and [ADR 42](adr/0042-complete-archives.md) the reasons. They are written to the `backups` volume on the application host.

An archive holds a PostgreSQL export, the original vehicle photos and attachments, the deployment settings that are not secret, app and schema versions and an integrity manifest. It never holds `ODX_SECRET_KEY`, `ODX_DB_PASSWORD`, `ODX_OIDC_CLIENT_SECRET`, `ODX_NTFY_TOKEN` or the credentials for IDrive e2. Keep `.env` separately. Its settings for Compose itself, such as `ODX_PORT` and `COMPOSE_FILE`, never reach the app and are not in the archive either.

Replicate complete archives to IDrive e2. Copy the [destination template](../deploy/backup.env.example) to the ignored local `deploy/backup.env` and fill in the endpoint, region, bucket and prefix. `deploy/replication.yaml` loads these settings and the untracked root `.s3_secrets` into the worker at runtime, and into nothing else. The credential file supplies AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY. Keep it out of Git and Docker builds. Use the same settings for authorized restoration. The worker then [copies each scheduled backup](local-setup.md#copy-backups-elsewhere) and reads it back, and [`fetch_backup`](local-setup.md#recover-from-a-copy) gets one onto a new host. [ADR 45](adr/0045-replication.md) has the reasons.

Verify destination access, scheduled replication and [restoration in isolation](local-setup.md#rehearse-in-isolation) before relying on backups. `tools/rehearse-replication.sh` does all three with synthetic data, against a disposable service or [the real destination](local-setup.md#rehearse-with-the-real-destination).

## Upgrades

Follow the [upgrade guide](upgrade.md). `tools/upgrade.py` checks storage, health, the local image and the copies of backups, makes a recovery point at the destination, coordinates migrations and restarts, and verifies readiness. It also goes back with the previous image and its backup. `tools/rehearse-upgrade.sh` rehearses both with synthetic data. `tools/rehearse-pwa-upgrade.sh` rehearses what [installed apps of the older release](upgrade.md#rehearse-installed-apps) do with unsent work. Keep Docker control outside the application.

## Local image release workflow

Build and retain versioned Odometrix images locally only. Never publish to a registry. `ODX_IMAGE` in `.env` chooses the one local image for web and worker. If built on another machine, transfer an image archive directly to the application host and load it locally. Configure Compose to avoid pulling Odometrix images. IDrive e2 holds data backups only.

Deploy explicitly, independently of merging. `tools/upgrade.py run` does so and stops before any change if a check fails. Then verify sign-in and everyday record access yourself. Retain the previous image and matching recovery archive.
