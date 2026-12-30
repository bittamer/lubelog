# Access and household sharing

## Sign-in

Support local, hybrid and OIDC-only modes. Use OIDC only for ordinary users on the application host, with Pocket ID v3 as the primary provider. Support one OIDC provider per installation through discovery. Follow the [Pocket ID guide](pocket-id.md), whose steps `tools/pocket-id.sh` tests against a real Pocket ID.

Provision authorized users with a personal garage on first sign-in. Use issuer and subject for identity, never automatic email matching. Populate display name and email when available. Allow optional group restriction. Disable public local registration by default.

Use secure server-managed cookies with sliding 30-day sessions and a configurable absolute limit, 180 days by default. Persist sessions on personal devices and offer shared-device mode, which ends a session after an hour without use and after 12 hours in any case. List active sessions, allow revocation and require recent authentication for sensitive actions. See [offline access](offline.md#device-access) for disconnected use. Revoking a session cannot reach a device that stays offline, so its copies open until their time is up.

Administrators choose at `/admin/` whether a first provider sign-in creates an account. Closed installations refuse unknown people with `registration_closed`, and only accounts an administrator created get in. No mode has a public sign-up page or endpoint.

Every signed-in session has a row in `UserSession`. That row holds its limits, its method and its latest proof, and a session without one is refused. Create and end sessions only through `apps/accounts/sessions.py`. Clients see the row's ID, never the session key.

Server-side commands create temporary administrators, repair identity links, restore administrative access and revoke sessions. A recovery link works once, for 15 minutes, in every mode. Only its hash is stored, and opening the page does not use it up. Its session has the limits of a shared device. The app never offers recovery, so OIDC-only mode keeps no permanent alternative sign-in route. See [local setup](local-setup.md#recover-access).

## Recent proof

Call `require_recent_authentication(request)` from `apps/accounts/sessions.py` in every sensitive action, before anything changes. It answers 403 with `reauthentication_required` when the last proof is older than 10 minutes. The app then asks and tries again through `withRecentProof` or `ConfirmIdentity`. So far this protects changing a password, revoking other sessions, deleting a vehicle for good and every form in the administration.

- A password proves the account that is signed in and leaves its session as it is.
- The identity provider is asked with `prompt=login` and `max_age=0`. The answer needs a fresh `auth_time` and must name an identity of the signed-in account. Any other account is refused, and nobody is signed in or created.
- A normal provider sign-in counts from its `auth_time`. Without that claim it proves nothing, because the provider may have remembered the person without asking.

## Garages

Every login method calls `ensure_personal_garage`, which creates the garage once and returns it afterwards. A new method must do the same.

In 1.0, enforce ownership and account isolation using the garage membership model. The shared roles, invitations and transfers below are post-1.0 behavior.

Each garage has exactly one owner. Viewers see the garage, records and analytics. Members can also create, edit and delete records and manage reminders. Only the owner can manage vehicles, invite people, change garage settings or delete the garage. No per-vehicle exceptions.

Owners can transfer garage ownership to an existing member with recent authentication and confirmation. Resolve shared ownership before account deletion. Invite via an expiring single-use link carrying a role. Require authentication and acceptance. No public directory or email service is needed.

## Installation administration

Installation administrators manage accounts, configuration, system health and backups. Application screens restrict vehicle data to explicit garage membership. Operators with database or file access can still access stored data.

Bootstrap the first permanent administrator via an operator command while registration remains closed. Vehicle photos and attachments follow the garage too: a stranger and an administrator without membership get the same 404 as for a file that does not exist, and a viewer cannot add or remove any. Exports and the printable history follow the garage in the same way, and a viewer may have them. They list files by name without opening them. Require recent authentication for permanent vehicle deletion, identity or credential changes and revocation of other sessions.

### Who owns which setting

| Where | Settings | Who |
| --- | --- | --- |
| `/admin/`, restricted Django Admin | User accounts, new accounts, offline duration, default language, upload limit, ntfy server, backup schedule and retention. Shows health and masked deployment settings. | Installation administrators |
| Settings in the app | Own garage, language, units, theme, [notifications](care.md#delivery), sessions and password | Every owner, for themselves |
| `.env` on the server | Database, signing secret, address, sign-in mode, provider, session limits, `ODX_NTFY_TOKEN` | Whoever has the server |
| `deploy/backup.env` and `.s3_secrets` on the server | Where copies of backups go, and the key. Only the worker reads them. The administration shows neither, only whether copies succeed. | Whoever has the server |
| Commands on the server | First administrator, recovery, passwords and identities of existing accounts, backups by hand, copying, fetching, checking and restoring them | Whoever has the server |

### Rules for the administration

[ADR 17](adr/0017-restricted-administration.md) gives the reasons, the [mockup](design/administration.html) the layout and `apps/operations/administration.py` the pages.

- Only `User` and `InstallationSettings` have pages. Never register a model that holds or points at a garage, vehicle, record or file, and never show one of their names in a list, message, log or job error.
- `is_administrator` decides, as in the API. Django's `is_staff` alone opens nothing and follows the role.
- Visitors sign in through the app, which returns them to the page they asked for. Django's own sign-in, sign-out and password pages are off.
- Looking needs a session. Opening or saving a form also needs [recent proof](#recent-proof), at `/admin/confirm/`.
- Filters accept only the names in `list_filter`. By default Django would answer guesses about password hashes and garages in the address.
- An existing account never gets a password or identity here, because whoever sets one can sign in as its owner. A new account starts with a password its administrator knows until the owner changes it.
- Accounts are turned off, never deleted. That ends their sessions and keeps their garage.
- Nobody changes their own role, and the last permanent administrator stays one.

Read settings through `installation.current()` in `apps/operations/installation.py`. Clients get what they need from `GET /api/v1/installation/`, which is public and must hold nothing private.

### Owner settings

Use Flutter for owner settings. Persist personal garage name and currency, language, display units, theme, dashboard visibility and analytics period. Allow owners to change currency only before the first monetary record. Enforce the lock on the server, explain it in Settings and preserve the currency of recorded amounts. Link to account sessions, documents, notification preferences, safe cache clearing and attribution. Review both the owner experience and operator layout before implementation.
