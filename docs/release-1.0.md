# Release 1.0

What was tested before 1.0.0, what still needs a person, and how to roll out and go back. The release candidate was tested on Linux with synthetic data on 31 December 2026. Production rollout and tagging remain pending.

## Evidence

| Check | Result |
| --- | --- |
| `tools/check-backend.sh` | 1535 tests, lint and types pass |
| `tools/check-frontend.sh` | 1082 tests, goldens, analysis and translations pass |
| `tools/api.sh --check` | Schema and Dart client match Django |
| `tools/e2e.sh` | 112 browser tests pass with the Chromium that Playwright pins. A backup, a refused damaged one and a restore follow, with 46 private files unchanged |
| `tools/pocket-id.sh` | 13 tests pass against Pocket ID 3.5.0 |
| `tools/rehearse-replication.sh` | Verified both a disposable destination and the configured off-site destination. After an interrupted upload and an outage, a fresh installation recovered all six private files with identical checksums. The rehearsal left zero backups under its test prefix. |
| `tools/rehearse-upgrade.sh` | From the version before this release to this one and back. Refused checks, a lost destination, a broken migration and an upgrade all end as they should |
| `tools/rehearse-pwa-upgrade.sh` | 6 installed Chromium apps carry unsent records and photos through an upgrade. Each arrives once |
| Firefox and WebKit, as [below](#other-browsers) | 3 tests pass in each |
| `tools/rehearse-proxy.sh` | 11 tests passed on a second Linux host using the same candidate image. The first host blocked bridge traffic. Its firewall stayed unchanged. |

### What the stories cover

| Criterion | Where |
| --- | --- |
| An expired cursor while an offline completion waits | `tools/e2e/test_release.py` restores a server behind the phone's back. The visit and its receipt arrive once although the first answer is lost (201, then 200), the server answers 410, and schedules, paused and planned work come back while a draft stays. `test_completion.py` and `completion_test.dart` do the same on each side. |
| A recurring payment | Planned in Care, paid offline, retried, counted once, corrected and deleted. The next year follows only from the payment. |
| Clearing copies | An unsent payment and its photo survive clearing and a restart, then arrive once. |
| Isolation | `backend/tests/test_isolation.py` takes every garage address from the URL map. Strangers and administrators get the same 404 as for a garage that does not exist, visitors 401, and nothing changes. |
| Permanent deletion | With a password in `test_vehicles.py`. With a passkey after a first Pocket ID sign-in in `tools/pocket_id/test_confirm.py`. |
| Seven years and five vehicles | Both legacy garages are imported. The phone, offline and in Dart, shows the same 58 figures as Django's spreadsheet for Costs, Energy, Distance and Maintenance. |
| Two services a year | Six visits without price, fuel or reading. Nothing unknown is shown as zero, and the next service is planned from the last. |

One defect was found and fixed. After a restore to a moment before a vehicle or reminder existed, a phone left open kept showing it until the next resume. See [ADR 26](adr/0026-history-replacement.md).

### Timings

Chromium 161 at phone size, from Add to the confirmed save, while other work kept the load near 14 on 16 threads. These are not times from a phone.

| Action | Measured | Target |
| --- | --- | --- |
| Odometer reading | 1.2 s, 1.8 s with the renderer for Safari and Firefox | 5 s |
| Repeat an expense | 0.6 s | 5 s |
| Parking | 0.7 s | 10 s |
| Fill-up | 0.8 to 1.4 s | 10 s |
| Oil change | 0.9 s | 15 s |
| Open a garage of 548 records | 1.0 s online, 0.9 s offline | None |

### Other browsers

One owner keeps a reading and a receipt while the server is stopped, at 393, 834 and 1280 pixels:

```sh
ODX_BROWSER=firefox tools/e2e.sh --no-build -n 0 -k outlive_an_outage
ODX_BROWSER=webkit tools/e2e.sh --no-build -n 0 -k outlive_an_outage
```

An offline launch took 0.5 to 1.8 s in Firefox and 0.9 to 4.2 s in WebKit, the slowest while two other suites ran. Playwright's WebKit on Linux shares its engine with Safari, but not its storage limits, keyboard, camera or installation. In a private window it has no private file system, and the app refuses to save there and says so.

## Open

These checks remain open. Desktop browser results cannot establish phone or production behavior.

| What | Why | Who and how |
| --- | --- | --- |
| Android Chrome on a phone | No phone here. The emulator did not start, so there is no Android result at all. | [Phone checks](#phone-checks) |
| Safari and the installed app on iOS | No iPhone or available iOS simulator in the device panel | [Phone checks](#phone-checks) |
| Production backup schedule, sign-in and daily capture | The off-site rehearsal used a disposable installation | [Roll out](#roll-out) |

### Phone checks

On one Android phone with Chrome and one iPhone with Safari, first in the browser, then from the home screen:

1. Sign in with Pocket ID. Close the app and open it again.
2. Add a reading, a fill-up and an expense with the phone's keyboard. The save button stays above it, and decimals can be typed.
3. Take a photo of a receipt with the camera, and choose a PDF.
4. Turn on airplane mode, close the app, open it from its icon, save a visit that completes a reminder, close it again and reconnect. The visit is there once, and the schedule moved once.
5. Check the count on Care, and with ntfy a message on the lock screen.
6. Look at both themes in daylight, use Back, and turn on reduced motion.
7. Note the phone, its system, the browser and how long steps 2 and 4 took.

## Roll out

Do these on the application host, from the commit that will be tagged. Keep addresses, account names and output that names them in private notes.

1. **Build** a named image, or [send it](upgrade.md#build-a-version) from another computer. Never push it.

   ```sh
   image=odometrix:1.0.0-$(git rev-parse --short HEAD)
   ODX_IMAGE=$image docker compose build
   docker image inspect --format '{{.Id}}' "$image"      # note it
   ```

2. **Copy** `.env`, `deploy/backup.env` and `.s3_secrets` somewhere safe outside the host. No backup holds them.
3. **Rehearse the destination** once with `tools/rehearse-replication.sh --destination deploy/backup.env .s3_secrets`. It uses a prefix of its own.
4. **Install or upgrade.**
   - *An installation runs already:* `tools/upgrade.py check "$image"`, then `tools/upgrade.py run "$image"` inside `tmux`. It makes a recovery point elsewhere before it migrates.
   - *The first one:* follow [local setup](local-setup.md), [Pocket ID](pocket-id.md) and the [reverse proxy](reverse-proxy.md), with `ODX_IMAGE` in `.env` set to the image. Turn on the backup schedule at `/admin/`.
5. **Check the server.** All three must pass:

   ```sh
   tools/check_deployment.py server
   tools/check_deployment.py public https://garage.example.com
   tools/check_deployment.py direct <ODX_TAILNET_ADDRESS>:8080   # from a device other than the proxy
   ```

6. **Check the backups.** `/admin/` says under **Copied off this server** that nothing waits. Then [restore the copy in isolation](local-setup.md#rehearse-in-isolation) and open a receipt.
7. **Check daily use.** Sign in with Pocket ID, open a vehicle, a record and one of its files, and save a reading on a phone. Sign out from Pocket ID's side once.
8. **Move from LubeLogger** only after that, with [import and reconcile](migration.md#reconcile), and keep its archive.
9. **Tag** the commit whose image runs: `git tag --annotate v1.0.0 --message "Odometrix 1.0.0"`.

## Go back

| Situation | What to do |
| --- | --- |
| `upgrade.py run` stopped before migrating | Nothing. The previous containers run again. |
| 1.0.0 misbehaves after an upgrade | `tools/upgrade.py recover --yes`, [soon](upgrade.md#go-back). It loses what the server received since. Unsent work stays on phones. |
| The host is lost | [Recover from a copy](local-setup.md#recover-from-a-copy) with the files from step 2 |
| Nobody can sign in | [`recover_admin`](local-setup.md#recover-access) on the server |

Keep these until the next upgrade has proved itself: the previous image, the 1.0.0 image with its noted ID, `.env.upgrade`, the archive `odometrix-before-upgrade-….tar.gz` at the destination, and the LubeLogger archive. Phones notice a restored server by themselves and send what they still hold once.

## Attribution

Odometrix is an independent rewrite of LubeLogger by Hargata Softworks. `LICENSE`, the README and **About** keep the MIT notice. The branch `legacy-lubelogger` stays at `b515838bf084d5c26a759b1d33ed476df6d93db8`.
