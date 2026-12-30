# Put the database and its files in one archive that proves itself

A complete backup is one gzipped tar. The manifest comes first, then a `pg_dump` of the database, then every private file below `media/`. The manifest holds the app and schema versions, row counts, the size and SHA-256 of everything else, and the deployment settings that are not secret. An archive gets its name only after it was read back in full, so an interrupted or damaged one never looks finished.

## One moment for both

The names of the files come from the same database snapshot as the dump. A file is written before the commit that names it, keeps its name and contents for good, and is deleted after the commit that forgets it. So every file in the snapshot was there. If one has disappeared by the time it is copied, somebody removed it, and the backup starts again from a new snapshot. Nobody has to stop working and nothing holds back a deletion.

A row can also name a file that was lost long ago, for instance after restoring a backup of the database alone. Refusing would leave that installation without any backup, so the manifest lists the file as missing and the command, the log and the restore say so. A media directory that is absent altogether stops the backup.

## Restoring

The archive is checked completely before anything changes. Files are then moved into place, and the database is replaced in one transaction that also compares row counts and refuses a row whose file the manifest does not list. If that fails, the files move back. Names must match a strict pattern, and only plain files are accepted, so an archive cannot write outside the media directory. It still contains SQL, and the checksums find damage, not forgery.

Files the archive does not mention stay where they are. They may be the only copy of something added since, and no address serves them.

## Secrets

Settings are sorted by hand into `PUBLIC` and `SECRETS` in `apps/operations/configuration.py`, and a test fails for one that is in neither. Archives carry the values of the first and the names of the second. Where the database and files are is left out, because a restored installation decides that anew.

## Schedule and retention

The `back_up` job runs at once when an administrator turns the schedule on, and then a day or a week after the last run finished. After three failed attempts it waits a day at most. Old archives are deleted only after a new one was read back, and only those with a scheduled name. If files were lost, the latest archive without a gap stays beyond the limit, or retention would delete the last copy.

A backup can outlast the minute after which a worker looks stale, so a thread keeps reporting while jobs run. It gives up after two hours, which lets the health check notice a job that hangs.

## Consequences

The first format, of the database alone, stays readable and `backup_database` still writes it. A complete archive has format 2, which earlier versions refuse. Making one reads every file three times and needs free space for one more archive. Replication to IDrive e2 can copy finished archives as they are and check them with `verify_backup`.
