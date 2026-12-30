# Undo a new entry against its original version

The brief save notice belongs to the account that made the entry. It carries the submitted values, the actual client ID returned by storage and the IDs of its files. Editing a record never offers this action.

Compare the unsent entry and its files inside the SQLite transaction that competes with the first send. If Undo wins, remove the rows together and reclaim the bytes after commit. Otherwise the server may already have accepted the record. Recover a missing server ID by repeating the same creation request. Only remove version 1 through the [authorized deletion endpoint](0028-record-corrections.md). A writer can repeat the exact DELETE against its tombstone after losing the answer. Another version, a 404 or a network error cannot confirm removal.

The account database keeps a short-lived `undo:<garage>:<client ID>` entry in LocalMeta. When files are pending, save their capture IDs as a JSON array before DELETE. Clear that array on a definite refusal. If the response never arrives, a record tombstone on the change feed can still retire those pending files. A confirmed deletion drops the record and its capture files together and replaces the array with an empty string. This blocks an older page or vehicle history from restoring the record or file metadata. Applying the matching feed tombstone retires the marker in the same transaction as the cursor. Late upload responses only update rows that still exist.

Keep these markers across restarts, session expiry and cache clearing. They contain no bytes or submissions and never request a later delete. Clear them with the account database on completed logout. A pending record or file still needs normal logout protection until it is removed or accepted.
