# Offline use and synchronization

## Device access

After an online sign-in, support offline launch and cached access for 30 days from the last successful server authentication by default. Administrators can change the duration at `/admin/`, and clients read it as `offline_days` from `GET /api/v1/installation/`. Offer a shared-device option to disable offline access. Keep data isolated by account and installation.

Cache profiles, thumbnails, complete structured history for accessible active vehicles, schedules, reminders, plans, analytics inputs, preferences and form suggestions. Support switching vehicles, search, dashboards and analytics offline. Fetch archived vehicles on demand. Cache complete historical aggregates with a timestamp when possible. Flag incomplete offline periods.

Allow new records, receipts, edits to unsent entries and maintenance completion through new records. Require the server for changes to synchronized records, vehicle or schedule management, sharing and administration.

**Built so far.** Every answer about the session says how long this device may open its copies, from the installation's **Days of offline access** setting (30 by default), never longer than the session itself, and nothing on a shared device or after a recovery link. Without an answer within 2.5 seconds the app opens the copies of whoever was here last. Once that time is over it says that the copy is locked until the server answers. A session that ended on the server closes the copies at the next contact. [ADR 18](adr/0018-offline-garage-copies.md) explains the choices.

| Kept on the device | How complete |
| --- | --- |
| Garage, vehicle profiles | All of them, archived ones too |
| Photos | A copy of at most 640 pixels for each active vehicle, and for others once shown |
| Records of active vehicles | All, refreshed at launch, resume, reconnection, after writes and once a minute while active |
| Records of an archived vehicle | None until somebody opens its history or taps its row in History, then all |
| Record counts by vehicle and month | All, with the time they were counted |
| Language, units, appearance, last used vehicle | Per account in this browser |

History marks a month as partial when the counts name records the device lacks. If nothing was ever counted, it says that months may be partial. A garage or history that never arrived is reported as not on this device, never as empty.

Signing out currently clears replaceable copies and retains unconfirmed records, drafts and proposed corrections for the same account. The warnings, export and discard choices around that, and clearing copies on request, come with [#26](https://github.com/bittamer/lubelog/issues/26).

## Correct or delete a record

Open a record in History. An unsent entry can be edited or deleted offline. Once an upload has started, wait for confirmation before changing it. Editing leaves attachments in place. Deleting requires confirmation and removes the record and its files. Sync or remove pending files before deleting a synced record.

Changes to synced records require an answer from the server. If someone else saved first, close the form to see their version. **Review my edit** reopens your proposed values against that version. Saving replaces the whole record. **Discard my edit** keeps the other version. A separate link in History also lets you review a proposal after a restart or if the original was deleted. These proposals are local to the account on this device. Clearing cached history preserves them.

## Save and retry

Validate and persist a new record locally with a permanent client-generated identifier before acknowledging success, even online. Update local history, dashboards and reminders immediately. Mark provisional results until accepted. Shared visibility follows server acceptance once household sharing ships.

Try the server on save, launch, resume, reconnection, periodically while active and on manual retry. Use increasing delays during outages. Check server reachability independently of general connectivity. Use background sync where available and retry in the foreground on return.

The device picks up changes one page at a time. An interrupted transfer resumes from the last page saved with its [cursor](adr/0021-garage-changes.md). Failed attempts wait five seconds, then twice as long each time up to five minutes. Returning to the app or coming online tries again immediately.

On cursor expiry, keep the old history visible until all replacement pages and counts arrive. [Replace history in one commit](adr/0026-history-replacement.md). An interrupted rebuild retries from the beginning. Saved drafts, queued and refused records, and pending file references and bytes survive either outcome. When Care arrives, preserve unsent completions and verify that retry cannot advance an occurrence twice.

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

Closed-app background delivery varies by browser. See [background synchronization](https://developer.mozilla.org/en-US/docs/Web/API/Background_Synchronization_API).

### What a browser may delete

A browser clears an origin as a whole: records, photos, preferences and the app itself, including records that still wait. After a sync on a personal device the app asks the browser to keep its storage, at most once a week until it agrees. The sync sheet shows the outcome as Protected or as something the browser may clear. A refusal changes nothing else.

| Browser | Answer to the request | Without that promise |
| --- | --- | --- |
| Chrome, Edge | Decided silently from how much the app is used | Cleared when the disk runs low, least recently used sites first. Up to 60% of the disk for one site. |
| Safari, and every browser on iOS that uses WebKit | Decided silently. Opening the app from the home screen counts in its favor. | The same 60%. With cross-site tracking prevention on, Safari also deletes what a site stored after seven days of browser use without a tap or click there. |
| Firefox | Asks the owner | Cleared when the disk runs low. 10% of the disk or 10 GiB, whichever is less. |

Even protected storage goes when the owner clears website data or removes the app, and private windows lose it when they close. Someone who logs rarely in a Safari tab should therefore add the app to the home screen and sync before staying away. The table follows [MDN](https://developer.mozilla.org/en-US/docs/Web/API/Storage_API/Storage_quotas_and_eviction_criteria) and [WebKit](https://webkit.org/blog/14403/updates-to-storage-policy/). Neither promises that a home-screen app is exempt from the seven-day rule.
