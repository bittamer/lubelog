# Offline use and synchronization

## Device access

After an online sign-in, support offline launch and cached access for 30 days from the last successful server authentication by default. Administrators can change the duration. Offer a shared-device option to disable offline access. Keep data isolated by account and installation.

Cache profiles, thumbnails, complete structured history for accessible active vehicles, schedules, reminders, plans, analytics inputs, preferences and form suggestions. Support switching vehicles, search, dashboards and analytics offline. Fetch archived vehicles on demand. Cache complete historical aggregates with a timestamp when possible. Flag incomplete offline periods.

Allow new records, receipts, edits to unsent entries and maintenance completion through new records. Require the server for changes to synchronized records, vehicle or schedule management, sharing and administration.

## Save and retry

Validate and persist a new record locally with a permanent client-generated identifier before acknowledging success, even online. Update local history, dashboards and reminders immediately. Mark provisional results until accepted. Shared visibility follows server acceptance once household sharing ships.

Try the server on save, launch, resume, reconnection, periodically while active and on manual retry. Use increasing delays during outages. Check server reachability independently of general connectivity. Use background sync where available and retry in the foreground on return.

On cursor expiry, rebuild cached history and Care data without replacing drafts, queued records, pending attachment bytes or unsent completions. Verify that an interrupted refresh can resume without advancing an occurrence twice.

The server recognizes a repeated submission and returns its existing result. Apply retry protection to files and reminder completion too. One occurrence can advance its schedule only once. Accept other valid records and explain if the occurrence was already completed.

## Quiet status and conflict resolution

Stay silent when synchronized. Use a subtle progress icon during sync and a small offline indicator with a pending count when relevant. Show failures or expired authentication inline. Avoid modal interruptions, repeated banners and push notifications for connectivity changes. Keep explicit save failures visible at the point of entry.

A tap opens the sync panel with last successful sync, pending records and files, manual retry and a Needs attention link to a dedicated conflict-resolution screen.

- Distinguish retries from independently entered possible duplicates. Compare vehicle, type, time, amount and reading. Allow manual review and keeping both. Defer complex duplicate detection. Never silently merge or delete.
- Keep rejected submissions and attachments available to the originating account. Explain the reason and which calculations remain provisional. Offer correction, reauthentication, retry, selection of another authorized vehicle, export or explicit discard as applicable. Enforce current permissions on the server.
- Preserve pending work and drafts across session expiry. Require the same account to sign in again before recovery and upload. On logout warn about unsynced work and offer sync, export, explicit discard or cancel. Clear personal device data on completed logout.

## Storage

Retain pending files and automatically cache recent attachments within a budget. The budget is 100 MB, and pending files do not count against it. Attaching works offline. Removing a file the server may already have needs the server. Show basic usage and allow clearing replaceable copies without losing drafts or pending uploads. Defer manual pinning and detailed storage controls.

Reclaim recent attachments and derived analytics first, then thumbnails, then replaceable records and schedules. Protect drafts and pending submissions and files ahead of all replaceable caches. Never automatically discard unsynchronized work. Report local persistence failures immediately.

Browser storage can be evicted and closed-app background delivery varies by browser. See [storage limits](https://developer.mozilla.org/en-US/docs/Web/API/Storage_API/Storage_quotas_and_eviction_criteria) and [background synchronization](https://developer.mozilla.org/en-US/docs/Web/API/Background_Synchronization_API).
