# Copy archives to S3 in resumable parts, and trust a copy only after reading it back

The worker copies each scheduled backup to an S3-compatible destination such as IDrive e2, as [ADR 9](0009-local-media-remote-backups.md) decided. It sends the [finished archive](0042-complete-archives.md) as it is, so whatever restores a local archive restores a copy. Archives made by hand go there with `replicate_backup`.

## When a copy counts

Before anything is sent, the local archive is verified once more. It then goes as a multipart upload with a Content-MD5 for each part, so nothing appears under its name until all of it has arrived. Finally the worker reads the whole object back and compares it byte by byte with the local archive. Only then is it marked as copied. An ETag would be cheaper, but services define it differently, and it says nothing about what a later download returns. The price is one download for each backup.

The object also carries the archive's SHA-256 as metadata. A download checks it and then verifies the archive against its own manifest, which works without the metadata too.

A copy that differs is sent again. An archive of the same name with other contents is never replaced, because it probably belongs to another installation with the same prefix.

## Interruptions

`BackupCopy` notes how far each archive got. After an outage or a restart the worker asks the destination which parts it has and sends the rest. If an answer was lost, or a restored database does not remember a copy, it finds the object, reads it back and sends nothing.

One run takes about a minute at most and always moves at least one part, because the worker runs one job at a time and reminders must not wait for a slow connection. The next run continues within seconds. After a failure it waits one minute, then twice as long each time up to an hour, for as long as it takes. Making backups is another job and never waits for this one. The web process has no part in any of it, so an outage cannot reach owners.

## What stays private

`deploy/replication.yaml` gives the destination and the credentials to the worker alone. The web process learns only that copies are made, through `ODX_REPLICATE_BACKUPS`, and reads the state from the database. Archives contain that database, so no row names the destination. The S3 library quotes addresses and buckets in its errors, so `apps/operations/remote.py` turns every one into the kind of problem, such as `AccessDenied (HTTP 403)`. HTTPS is required except on this computer.

## Nothing deletes a copy

Retention applies to the local archives only. Copies are the last resort after a mistake, a broken disk or an intruder on the server, and a rule that follows the server would follow it there as well. The credentials therefore need no permission to delete objects. Copies add up, and an operator removes old ones at the destination. A rule there that deletes by age alone is dangerous, because it also deletes the last copies once backups stop.

## Consequences

boto3 becomes a dependency. It is told not to use its newer default checksums, which not every S3-compatible service accepts.

Parts are 8 MiB and grow for archives beyond 78 GiB, because S3 allows 10,000 of them. A single part has to get through in one go. Every continued run is a row in the job table, which `clear_jobs` removes after two weeks.

An upload that is never finished keeps its parts at the destination. The worker removes those it knows of. A lifecycle rule for incomplete uploads covers the rest.
