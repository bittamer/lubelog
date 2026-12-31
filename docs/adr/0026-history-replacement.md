# Replace expired history in one transaction

[ADR 21](0021-garage-changes.md) commits ordinary changes one page at a time. After a cursor expires the old history may belong to a different database branch. Merging a prefix would show a mixture of both, and entries absent from the new branch might never receive a tombstone.

On expiry, remember the synced record IDs in this garage and collect the authorized feed from the beginning in memory. Fetch the vehicles, the reminders and the counts before writing. Ask for the first two whatever the replay says, because a branch that never had them mentions none. In one SQLite transaction check the original cursor, remove old synced records missing from the replay, apply pages in order including tombstones and attachment metadata, and save the counts and final cursor. Archived history can be fetched again on demand. A record confirmed during the download was outside the original set and cannot be removed by omission.

Drafts and unconfirmed submissions are local work. They never participate in replacement. [ADR 20](0020-private-attachments.md) still applies to files. An older backup may lack an original, so only an explicit removal permits dropping a synced file reference. Reclaim its bytes after commit. A pending file keeps its reference and bytes even on a removal until upload resolves its status.

An interruption costs another download. Memory use scales with feed pages, without attachment bytes. This avoids holding a write lock over the network or persisting a second history. If the journal grows too large, revisit staging alongside journal compaction.
