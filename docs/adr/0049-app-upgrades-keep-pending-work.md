# Keep pending work readable, sendable or exportable across versions of the app

A phone can hold a record and its photo for weeks and then meet a newer server and a newer app at once. The device has the only copy, so no upgrade may drop it, send it twice or let it block other work. [`tools/rehearse-pwa-upgrade.sh`](../upgrade.md#rehearse-installed-apps) proves this with a real older release.

## The storage knows its version, and only moves forward

A migration of the device's database runs in one transaction with its version number and adds only what is missing. The second half matters because Drift also "upgrades" a newer database to an older app's version. An older app can come back from its own cache, from a second window or after [going back](0047-upgrade-with-a-recovery-point.md). It noted its lower number on newer tables, and the next update then failed on a column that already existed. The records were safe but nothing could open them.

From now on an app refuses storage from a newer one and changes nothing. It also refuses tables that an older window still holds open in a shared worker, because Drift skips the migration there. In both cases it says that another version is open, keeps everything and tries again by itself.

## An entry this version cannot read steps aside

A later version may drop a category or change the shape of a detail. Such an entry would break every list that shows it, and the queue would stop at it. The app therefore checks each record before showing or sending it. One it cannot read is never sent and never changed. It waits in Needs attention as an entry from another version, with its files, for export or explicit discard. Every sync looks again, so a version that knows it sends it without being asked.

An entry the server refuses under a newer contract takes the [usual way](0032-conflict-resolution.md) through the same screen, where it can also be corrected.

## The server keeps accepting what older apps send

Under `/api/v1/` a new request field is optional, and leaving it out means what it meant before. A repeat of a submission from before an upgrade has to get the same record or file, which is why the server compares only the fields it was sent. `backend/tests/test_older_clients.py` holds the bodies of an older app. They are never brought up to date.

## The new shell takes over at its first launch

The browser may find a new service worker before the app asks for one. The page now activates that worker too, and speaks only to the newest one. A message to the worker being replaced could keep it busy, and the old app would then have stayed in the cache for offline launches.

## Consequences

Apps released before this decision still note their number on newer storage. That is now harmless. After going back to an older release, an app with this rule waits for the newer one instead of opening its storage, so records are out of reach on that device until the installation is upgraded again. That is better than an older app changing tables it does not know.
