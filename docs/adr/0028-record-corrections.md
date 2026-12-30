# Correct a record in place against the version the owner reviewed

A pending record is safe to change offline until its first upload starts. After that, a lost answer can mean that the server already accepted it. Compare the whole local row in the same SQLite transaction that replaces or discards it. An upload that starts later reads the corrected row. An earlier upload wins the race and the owner can review the correction separately. Keep the same client ID and receipt links.

For a synced record, send the full creation payload for its original type and the expected version. Keep server ID, client ID, garage, vehicle, type, author and creation time fixed. The server checks membership and locks the garage, vehicle and record before comparing versions. One transaction replaces the details and linked reading, maintains the currency lock and advances the record version. The [change feed](0021-garage-changes.md) publishes the result. A stale version cannot replace or delete a newer one.

Ordinary incremental updates ignore versions older than the local copy. A [full replacement after cursor expiry](0026-history-replacement.md) can restore earlier versions from a backup. A note may keep its existing reference after the target disappears. A changed reference must name a different, live record on the same vehicle.

Keep a stale proposal in the account database separately from History. It never contributes to totals or enters the upload queue. The owner sees the current record before reopening the proposal against that version. A proposal whose original disappeared remains available for review and discard. Never turn it into a creation automatically.

Deletion keeps the record identity reserved and sets the deletion time. Clear associated attachments in the same transaction, then remove their files after commit. The feed sends both kinds of tombstone. An old creation retry cannot revive the entry.
