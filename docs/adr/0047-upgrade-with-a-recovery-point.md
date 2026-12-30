# Upgrade by hand, with a recovery point made while nothing writes

An operator upgrades with `tools/upgrade.py`, which runs on the application host and drives Compose. The application itself never controls Docker, and no job upgrades anything. The [upgrade guide](../upgrade.md) has the steps.

## One name for one build

`ODX_IMAGE` in `.env` chooses the image of web and worker. The tool changes it together with the database, so that a later `docker compose up` never starts the wrong version. Names like `latest` and `local` are refused as a target. The tool also notes the image's ID, because a name can move to another build. Before an upgrade it gives the running image a name if its own is gone, or pruning would delete the way back.

## The new version checks

Only the new version knows which migrations it brings, so `check_upgrade` runs from the new image in a container of its own while the previous version keeps working. It reads in a read-only transaction and asks only for columns by name, because its models may be ahead of the database. An unknown migration means that the database is newer, and Django alone would not object to that.

Everything that can be known in advance is asked before anything stops. A failed check therefore leaves the same containers running.

## Writers stop first

The recovery point is made after web and worker have stopped. A backup made while people work would be older than the last record that a phone was told is saved, and going back would lose it silently. The price is that the server is away while the backup is copied and read back. Owners keep recording offline meanwhile, so waiting is cheaper than losing.

Until the first migration the containers of the previous version still exist. If the copy fails or somebody interrupts, exactly those start again.

## Going back means the previous image and its backup

Migrations are not reversed. Few would be tested backwards, and one that dropped a column can't bring it back. The previous image and the archive it made itself belong together, and the archive comes from the destination even if a local one exists. That proves each time that the copy is usable, and its checksum is compared with the one noted during the upgrade. A failed upgrade does not go back by itself, because an operator may prefer to look first.

## Consequences

An installation without copies elsewhere can't use the tool. What was entered after an upgrade is lost on the server when going back, which is why `recover` asks for `--yes`. Devices notice that the server's history changed and [start again](0021-garage-changes.md).

A new image needs `check_upgrade`, so the tool can't move to a version older than itself. Keep `backup_installation`, `replicate_backup`, `fetch_backup`, `restore_installation` and their options stable, because the tool of a newer checkout calls them in the previous image.
