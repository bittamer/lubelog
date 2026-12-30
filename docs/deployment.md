# Odometrix deployment target

Use separate application and reverse proxy hosts. Nginx Proxy Manager handles public routing and TLS certificates. Keep installation-specific hostnames and routing details in private operator notes.

See the [local setup guide](local-setup.md) to build, start and bootstrap an installation. Use HTTPS for production browser access and localhost for development. Follow the [reverse proxy guide](reverse-proxy.md) to set up, check and repair this topology. `tools/rehearse-proxy.sh` rehearses it on one computer.

## Routing and services

Forward the single web and API origin from the proxy to the application host over Tailscale. The gate in `deploy/gate.yaml` admits only the trusted proxy, checks that it received HTTPS and removes all forwarded headers. Web then listens on localhost only. Keep PostgreSQL on the private application network.

Django sends every security and isolation header. Do not add Cross-Origin-Opener-Policy, Cross-Origin-Embedder-Policy or Content-Security-Policy at the proxy, because a duplicated opener policy turns off the isolation that offline storage needs. Forward the public Host header unchanged. Cookies and trusted origins follow ODX_PUBLIC_ORIGIN, so Django reads no forwarded headers. Let the proxy send HSTS.

Docker Compose runs three services, and the gate as a fourth where it is used. The web process serves Flutter, Django and authentication. A worker using the same image runs reminders, notification delivery and maintenance jobs with PostgreSQL-backed scheduling. PostgreSQL is the third service. Web and worker share one image. The worker joins only the private network, unless `deploy/ntfy.yaml` gives it a way out for [messages](local-setup.md#send-messages-with-ntfy). Use local persistent storage for the database, backups and authenticated media including vehicle photos, attachments and thumbnails. Use Django's storage abstraction for media. Vehicle photos and attachments are in the `media` volume, mounted at `/media` in web and worker. Let the proxy accept request bodies of at least 16 MB, or files near the default limit of 15 MB fail before they reach Django. Raise both together.

Configure the database, signing secret, hostname, proxy trust, OIDC, authentication mode and storage through deployment settings. Administrators manage registration, notifications, offline duration, locale, attachment limits, backups and users at `/admin/`, as [settings ownership](access.md#who-owns-which-setting) lists. Mask sensitive settings and keep secrets outside Flutter and the database. The proxy may limit `/admin/` to trusted networks. The app itself does not need it.

## Backup and recovery

**Built so far:** manual, database-only backups with `backup_database` and `restore_database`. They cover accounts, sessions, installation settings and records, including the list of attachments, but not media files, and stay on the application host. After restoring one without the `media` volume, attachments are listed but cannot be opened. Administrators can already choose a schedule and how many backups to keep, but nothing acts on it yet. The rest of this section is the target for issues [#47](https://github.com/bittamer/lubelog/issues/47) and [#48](https://github.com/bittamer/lubelog/issues/48). Each archive names its scope in its manifest. See the [local setup guide](local-setup.md#back-up-the-database) for the commands.

Support manual and scheduled archives with configurable retention. Include a PostgreSQL export, original vehicle images and attachments, non-secret restoration configuration, app and schema versions and an integrity manifest. Maintain required secrets separately. Restore via management commands and test restoration automatically.

Replicate complete archives to IDrive e2. Copy the [destination template](../deploy/backup.env.example) to the ignored local `deploy/backup.env` and fill in the endpoint, region, bucket and prefix. Load these settings and the untracked root `.s3_secrets` into the backup worker at runtime. The credential file supplies AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY. Keep it out of Git and Docker builds. Use the same settings for authorized restoration.

Verify destination access, scheduled replication and restoration in isolation before relying on backups.

## Upgrades

Use versioned images with explicit Compose upgrades, pre-upgrade backup support, coordinated migrations, health and readiness checks. Accommodate stale PWA versions and preserve pending submissions. Keep Docker control outside the application.

## Local image release workflow

Build and retain versioned Odometrix images locally only. Never publish to a registry. Use the same local image for web and worker. If built on another machine, transfer an image archive directly to the application host and load it locally. Configure Compose to avoid pulling Odometrix images. IDrive e2 holds data backups only.

Deploy explicitly, independently of merging. Check disk capacity and database health, create and verify a complete backup, confirm replication to IDrive e2, and confirm the selected local image is available. Run coordinated migrations, restart services and verify readiness, sign-in and everyday record access. Retain the previous image and matching recovery archive.
