# Upgrade Odometrix

`tools/upgrade.py` moves an installation to another local image and back. It runs on the application host and needs only Python and Docker. It never pulls or pushes an image, and nothing upgrades by itself. [ADR 47](adr/0047-upgrade-with-a-recovery-point.md) has the reasons.

An upgrade needs an installation that [copies its backups elsewhere](local-setup.md#copy-backups-elsewhere), with at least one copy complete.

## Build a version

Give every build a name of its own. The tool refuses `latest` and `local`, because they don't say which build they mean.

```sh
image=odometrix:0.2.0-$(git rev-parse --short HEAD)
ODX_IMAGE=$image docker compose build
```

Set `ODX_IMAGE` for that one command only. Without it, `docker compose build` reuses the name of the version that runs. The tool refuses to work while the shell exports it, because it would win over `.env`.

If you built on another computer, send the image straight to the application host. Never use a registry. Compare the checksums before loading it.

```sh
docker image save "$image" | gzip > odometrix-image.tar.gz
sha256sum odometrix-image.tar.gz
scp odometrix-image.tar.gz application-host:
ssh application-host 'sha256sum odometrix-image.tar.gz && docker image load --input odometrix-image.tar.gz'
```

Check out the same version of this repository on the application host. That changes no running container.

## Upgrade

```sh
tools/upgrade.py check odometrix:0.2.0-1a2b3c4
tools/upgrade.py run odometrix:0.2.0-1a2b3c4
```

`check` changes nothing. `run` begins with the same checks and stops there if one fails, with the installation still running:

| Check | Why |
| --- | --- |
| The image has a version, is here, fits this computer and is what Compose would start | Nothing is pulled. A file in `COMPOSE_FILE` may still name another image. |
| Web, worker and PostgreSQL are healthy, and the installation is ready | An upgrade is no repair. |
| The running image is still here | It is the way back. |
| The new version knows every migration in the database | An older version can't take over a newer database. |
| Every tracked backup was copied, and the latest available copy matches a checksum saved by this installation | The recovery point has to get there. |
| There is room for a recovery point, the migrations and going back | `--keep-free 5` leaves 5 GiB free instead of 1. |

Then it does this, in order:

1. It stops web and worker. Phones go on [offline](offline.md) and send their records later.
2. With the previous version it makes a complete backup named `odometrix-before-upgrade-<UTC time>.tar.gz`, copies it to the destination and reads the copy back.
3. It writes the new image to `ODX_IMAGE` in `.env`, and what it needs for going back to `.env.upgrade` beside it.
4. It runs the migrations with the new image, then starts web, then the worker.
5. It checks that both are healthy and ready from the new image, that sign-in answers and that garages stay private.

Phones pick up the new app at their next launch with a connection, together with [what they still hold](offline.md#after-an-update). Nobody has to sync before an upgrade.

Afterwards sign in yourself and open a vehicle, a record and one of its files. The tool has no account and can't do that for you.

Owners can't reach the server from step 1 to step 4. Most of that time goes into sending the backup and reading it back, so look at how large and how fast the last scheduled copy was. Run it inside `tmux` or `screen`. If the terminal goes away before step 4, the previous containers start again.

## If something fails

| What it says | State | What to do |
| --- | --- | --- |
| The upgrade did not start | Nothing changed | Fix what failed and run it again |
| The previous version runs again | The recovery point could not be finished. The same containers go on with the same data. | Look at the destination. The worker may still finish the copy by itself. Delete the archive from `/backups` when you no longer need it. |
| The upgrade did not finish | `.env` names the new image, and the database may be half migrated | Go back, as below |

If the computer or the tool was killed, look at `.env.upgrade`. If the state is `recovering`, follow the recovery instructions below. If the state is `migrating`, either go back or finish with `docker compose up --detach --wait` and `tools/upgrade.py finish`.

## Go back

```sh
tools/upgrade.py recover          # says what would be replaced
tools/upgrade.py recover --yes
```

This fetches the recovery point from the destination and compares it with the checksum noted during the upgrade. Only then does it stop web and worker, restore the database and files with the previous image, and start that image. A failed fetch leaves the running app untouched. Once restoration starts, the state is `recovering`. If it fails or is interrupted, keep web and worker stopped and retry `tools/upgrade.py recover --yes` after addressing the cause. Restarting the newer version could migrate the restored database again.

**Everything entered since the upgrade is lost on the server**, so go back early or not at all. Changes that a phone has not sent yet stay on the phone. If the newer app changed the phone's storage, the older one may not open it, and they wait there until you upgrade again. Files added since stay in the `media` volume, but nothing shows them.

Never start an older image on a newer database by editing `ODX_IMAGE`. The schema no longer fits, and nothing would tell you.

On a new host, or if `.env.upgrade` is gone, set `ODX_IMAGE` in `.env` to the previous image and follow [Recover from a copy](local-setup.md#recover-from-a-copy) with `--name odometrix-before-upgrade-….tar.gz` in place of `--latest`.

## What to keep

Keep the previous image and its recovery point until the next upgrade has proved itself. If the running image had no name of its own any more, for instance because `odometrix:local` was built again, the tool names it `odometrix:kept-…` so that `docker image prune` leaves it alone. Nothing deletes old images or recovery points. Remove them yourself:

```sh
docker image ls odometrix
docker compose exec worker ls -l /backups
```

## Rehearse

`tools/rehearse-upgrade.sh` does all of this with disposable installations and synthetic data:

```sh
tools/rehearse-upgrade.sh                                             # both versions from this checkout
tools/rehearse-upgrade.sh --from odometrix:0.1.0-1a2b3c4              # from an image you keep
tools/rehearse-upgrade.sh --destination deploy/backup.env .s3_secrets # with the real destination
```

Four installations run side by side. One is refused for every kind of reason, one loses its destination during the recovery point, one meets a migration that breaks halfway, and one is upgraded and used. The last two then go back with the previous image and the copy from the destination, after their own archives were deleted. The next version always gets two migrations that exist only in the rehearsal, so that there is something to migrate.

With `--destination` it works under new prefixes that begin with `odometrix-rehearsal-` and empties them at the end, as [the rehearsal of copies](local-setup.md#rehearse-with-the-real-destination) does, and leaves out the outage. It never touches a running installation. It needs about 1.5 GB of memory and prints neither the destination nor the key. Set `ODX_PARTS` from 1 to 4 to limit parallel rehearsals. Use `ODX_PARTS=2` to run two at a time, for instance when Docker has no addresses left for more networks.

### Rehearse installed apps

`tools/rehearse-pwa-upgrade.sh` upgrades a disposable installation while six installed apps of the previous release hold unsent work:

```sh
export CHROMIUM_PATH=/path/to/chrome                                  # a full Chromium, not the headless shell
tools/rehearse-pwa-upgrade.sh                                         # builds the older release and this checkout
tools/rehearse-pwa-upgrade.sh --from odometrix:0.1.0-1a2b3c4 --to odometrix:0.2.0-5d6e7f8
```

Each app has a Chromium profile of its own and installs the PWA the way the browser does. Its launcher stays inside the rehearsal. The older release is built from the last commit with device schema 10, so the phone's storage migrates as well as the database. `--from` accepts any image whose device schema is 10. The server after the upgrade also wants a label on every payment, which the older app cannot know.

| Story | What it shows |
| --- | --- |
| Never sent, and signed out during the upgrade | The same account signs in and one record and one photo arrive |
| The record's answer was lost before the upgrade | The repeat gets 200, then its photo follows |
| The photo's answer was lost before the upgrade | The repeat gets 200, and one file is on the disk |
| The older app stays open and talks to the new server | Its record is taken once, although the answer is lost and the app is then replaced |
| The new server refuses an entry | It can be exported and corrected, and the entry behind it is sent |
| The new app cannot read an entry | It can be exported, and goes out once it can be read again |

It takes three to five minutes with both images at hand and swaps the images without `tools/upgrade.py`, because the older release predates the commands that tool needs. It opens at most three browsers at once. Set `ODX_BROWSERS` to change that.
