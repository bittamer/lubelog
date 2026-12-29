# Access and household sharing

## Sign-in

Support local, hybrid and OIDC-only modes. Use OIDC only for ordinary users on the application host, with Pocket ID v3 as the primary provider. Support one OIDC provider per installation through discovery. Follow the [Pocket ID guide](pocket-id.md), whose steps `tools/pocket-id.sh` tests against a real Pocket ID.

Provision authorized users with a personal garage on first sign-in. Use issuer and subject for identity, never automatic email matching. Populate display name and email when available. Allow optional group restriction. Disable public local registration by default.

Use secure server-managed cookies with sliding 30-day sessions and a configurable absolute limit, 180 days by default. Persist sessions on personal devices and offer shared-device mode. List active sessions, allow revocation and require recent authentication for sensitive actions. See [offline access](offline.md) for disconnected use.

Provide server-side recovery commands to create temporary local administrators, repair identity links, restore administrative access and revoke sessions. Avoid permanent alternative sign-in routes in OIDC-only mode.

## Garages

Every login method calls `ensure_personal_garage`, which creates the garage once and returns it afterwards. A new method must do the same.

In 1.0, enforce ownership and account isolation using the garage membership model. The shared roles, invitations and transfers below are post-1.0 behavior.

Each garage has exactly one owner. Viewers see the garage, records and analytics. Members can also create, edit and delete records and manage reminders. Only the owner can manage vehicles, invite people, change garage settings or delete the garage. No per-vehicle exceptions.

Owners can transfer garage ownership to an existing member with recent authentication and confirmation. Resolve shared ownership before account deletion. Invite via an expiring single-use link carrying a role. Require authentication and acceptance. No public directory or email service is needed.

## Installation administration

Installation administrators manage accounts, configuration, system health and backups. Application screens restrict vehicle data to explicit garage membership. Operators with database or file access can still access stored data.

Bootstrap the first permanent administrator via an operator command while registration remains closed. Use restricted Django Admin for installation controls. Verify that operator access alone exposes no private vehicles, records or files, including through search and direct URLs. Require recent authentication for permanent vehicle deletion, identity or credential changes and revocation of other sessions.

Use Flutter for owner settings. Persist personal garage name and currency, language, display units, theme, dashboard visibility and analytics period. Allow owners to change currency only before the first monetary record. Enforce the lock on the server, explain it in Settings and preserve the currency of recorded amounts. Link to account sessions, documents, notification preferences, safe cache clearing and attribution. Review both the owner experience and operator layout before implementation.
