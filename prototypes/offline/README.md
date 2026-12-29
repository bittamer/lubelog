# Offline capture prototype (M0, issue #3)

Disposable. It tests whether a Flutter web app can save an odometer reading and a receipt photo with no server, survive a browser restart, and replay once. Do not build on this code. Carry over the findings.

**Result:** feasible in Chromium, Firefox and Playwright's WebKit on Linux, with SQLite and receipt files both in the origin private file system (OPFS). Real phones, Safari and installed PWAs are untested.

## How it works

| Part | Choice |
| --- | --- |
| Records | Drift 2.36.0 and SQLite 3.55 (WebAssembly) in a worker, stored in OPFS |
| Receipt bytes | One OPFS file per attachment, outside SQLite. SQLite holds name, size and SHA-256 |
| Save | Write and verify the file, then commit entry and metadata in one transaction, then confirm |
| Replay | Permanent client ID per entry and file. File first, then record. Accepted only after a complete reply naming that ID |
| Offline start | [`web/sw.js`](web/sw.js) caches the whole app, 16.4 MiB before compression |
| Server | [`server/server.mjs`](server/server.mjs), a loopback endpoint that can commit and then lose its reply |

## Reproduce

Tested with Flutter 3.50.2, Node 26.12 and Playwright 1.66.1.

```sh
npm ci
npx playwright install   # skip if the browsers are present
tool/build.sh            # fetches checksum-pinned SQLite and Drift files, builds, lists the offline cache
npx playwright test
node tool/summary.mjs    # one line per test, with measurements
```

`CHROMIUM_PATH`, `FIREFOX_PATH` and `WEBKIT_PATH` select other browser binaries. `WORKERS` sets parallelism. Off Ubuntu, `tool/webkit_libs.sh` makes a private WebKit copy with the libraries it lacks. For manual use, run `node server/server.mjs` and open the printed address. `LOSE_FILES=1 LOSE_RECORDS=1` loses the first replies.

After changing tables, run `dart run build_runner build`.

## Evidence

Review run after separating receipt directories by database storage type on 2026-12-28 — **48 passed, 3 skipped, 0 failed**. Chromium, Firefox and WebKit all preserved the pending receipt checksum after switching from OPFS to the IndexedDB experiment and back. The same three quota tests listed below were skipped.

Initial run on 2026-12-28, Linux x86-64 desktop: **45 passed, 3 skipped, 0 failed**. The crash, lost-response and SQLite quota tests were then repeated four times per engine: 32 passed, 4 skipped. Raw output is in [`evidence/results.txt`](evidence/results.txt).

| Test | Chromium 159 | Firefox 162 | WebKit 27.2 |
| --- | --- | --- | --- |
| Reading and receipt survive offline reload and restart, then replay once | passed 9 s | passed 11 s | passed 10 s |
| Entries confirmed just before the browser is killed are still there | passed 11 s | passed 15 s | passed 14 s |
| Browser killed between a lost response and the retry does not duplicate the entry | passed 7 s | passed 9 s | passed 7 s |
| Two tabs save and sync at the same time without loss or duplicates | passed 6 s | passed 6 s | passed 6 s |
| File left behind by a crash before the row commit is removed at the next start | passed 3 s | passed 5 s | passed 3 s |
| Request the browser resends by itself is recognized by the server | passed 4 s | passed 4 s | passed 4 s |
| Version 1 storage migrates with its unsent entry, and queries agree after restart | passed 7 s | passed 9 s | passed 8 s |
| Interrupted migration rolls back and completes at the next start | passed 3 s | passed 5 s | passed 4 s |
| Full storage while writing the receipt shows no save confirmation and keeps the form | passed 6 s | passed 14 s | passed 6 s |
| Full storage while SQLite commits rolls back the entry and its receipt | passed 7 s | passed 14 s | skipped |
| Start with no space left is refused, and history returns once space is freed | passed 4 s | skipped | skipped |
| Save recovers without a page reload after reopening the database failed too | passed 6 s | passed 9 s | passed 7 s |
| IndexedDB after a failed flush, reopening the database | passed 7 s | passed 9 s | passed 7 s |
| IndexedDB after a failed flush, without reopening the database | passed 7 s | passed 9 s | passed 7 s |
| Without cross-origin isolation headers | passed 1 s | passed 4 s | passed 2 s |
| Losing the isolation headers later must not show an empty history | passed 4 s | passed 8 s | passed 5 s |
| Query median, latest | 2.8 ms | 1.8 ms | 1.8 ms |
| Query median, search | 4.5 ms | 3.0 ms | 3.1 ms |
| Query median, monthly | 7.7 ms | 7.7 ms | 5.9 ms |

Offline means the server process is stopped. Restart means every browser process ends and a new one opens the same profile.

| Acceptance check | Test |
| --- | --- |
| Persistence across reload and restart | [`offline.spec.mjs`](e2e/offline.spec.mjs): offline capture, reload and restart. Three saves, each followed by `SIGKILL` |
| Migration | [`schema.spec.mjs`](e2e/schema.spec.mjs): version 1 with 9,001 rows upgrades and keeps its unsent entry. An interrupted upgrade rolls back and completes at the next start |
| Queries | Same file: latest 50, note search and monthly distance checked against known values, repeated after restart. Medians are in the table above |
| Lost response | `offline.spec.mjs`: file and record replies both lost, then retried. One record, one file. Also with a browser kill before the retry, and with two tabs |
| Quota failure, no false confirmation | [`storage-failure.spec.mjs`](e2e/storage-failure.spec.mjs): "Not saved", nothing stored, form kept, later save works |

How each engine's failure was produced matters:

| | Receipt too large | SQLite cannot grow | No space at start |
| --- | --- | --- | --- |
| Chromium | Browser quota | Browser quota | Browser quota |
| Firefox | Browser quota | Browser quota | Not tested |
| WebKit | Injected exception | Not tested | Not tested |

![Entry and receipt after an offline restart](evidence/offline-after-restart-chromium.png)
![Refused save with the form kept](evidence/storage-full-chromium.png)

## Findings that affect production

1. **Do not use `WasmDatabase.open` as is.** It picks a backend silently. When Chromium lost its isolation headers after an entry was saved, it opened a new, empty IndexedDB database and showed no history. Probe, accept only OPFS and refuse otherwise.
2. **Chromium needs two response headers** for SQLite in OPFS: `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp`. Firefox and the tested WebKit do not. Verify one copy of each header on the app responses. See the Pocket ID check below.
3. **IndexedDB is unsafe as a quiet fallback.** SQLite commits in memory before the flush. After a failed flush, the app still listed an entry that storage never had and refused the next save. Closing and reopening the database after any failed write fixed both. With IndexedDB in a shared worker, another open tab would keep the stale copy alive (from reading the source, not tested).
4. **Treat every write error as possibly full storage.** SQLite reports a generic error code 1, not "disk full". Firefox adds a failed rollback error. Reopen, check what was stored, then answer. If reopening fails, close that connection too, or Drift's worker keeps serving the failed one until the page reloads.
5. **With no space left the app cannot open its database at all**, even to read. Production needs a recovery screen that can free replaceable caches.
6. **Browsers resend by themselves.** Chromium and Firefox repeated a POST after a reused connection dropped, without telling the app. Server-side recognition of the ID is required even with no app retry.
7. **Set `user_version` inside the migration transaction.** Drift writes it afterwards. A crash in between would leave new columns with the old version, and later starts would fail (from reading the source).
8. **Use `PRAGMA synchronous = EXTRA`.** Drift's OPFS file system flushes the retired journal marker only then (from reading the source). Power loss was not tested.
9. **Replace Flutter's default bootstrap.** It registers its own cleanup service worker, which reloaded the page endlessly against ours.
10. **Bundle CanvasKit and fonts.** The default build loads CanvasKit from a CDN. After the offline restart, the main test fails on any request to another host.

## Integration check with #4

In a temporary copy of the authentication prototype, the local HTTPS proxy added
both headers to app responses. Chromium reported `crossOriginIsolated === false`
because Django already sent the opener policy. With Django sending the opener
policy and nginx adding only the embedder policy on the app host, Chromium
reported isolation before sign-in and after reload. The Pocket ID 3.5.0
round trip passed with a virtual passkey, a saved garage edit and provider
sign-out. This check exercised the auth prototype with those headers. Recheck
the combined app and its service worker on mobile before adopting this setup.

## Recommendation

Adopt Drift on OPFS, with receipts as separate OPFS files, subject to the phone checks below. Keep it behind a small storage interface that owns backend choice, reopening and the save order. Refuse to capture where OPFS is unavailable, and say so. Do not ship an IndexedDB fallback unless a supported phone needs one.

Settle before M2: minimum browser versions, a persistent-storage request (`navigator.storage.persist()`), the update flow for the cached app, and a draft that survives while the camera is open.

## Emulator validation (2026-12-29)

Validated end-to-end on both an **iOS Simulator** (iPhone 18 Pro, iOS 27.2 Safari) and an **Android Emulator** (`T3_Pixel`, Android 17 / API 37, Chrome 158, COOP/COEP over loopback `adb reverse`):

| Check | iOS 27.2 Safari (iOS Simulator) | Android 17 Chrome 158 (Android Emulator) |
| --- | --- | --- |
| Storage backend | `opfsLocks` (OPFS + Web Locks) | `opfsLocks` (OPFS + Web Locks) |
| Offline startup after stopping server | Passed | Passed |
| Receipt photo attachment | Photo Library picker (`39,536` bytes, exact SHA-256); Simulator has no camera so "Take receipt photo" falls back to `Photo Library` / `Choose File` | Real emulated `com.android.camera2` shutter capture (`67,747` bytes, exact SHA-256); page did **not** reload and form inputs survived |
| Offline save & browser force-close/restart while offline | Passed (`45678 km · pending`, receipt thumbnail intact) | Passed (`54321 km · pending`, camera receipt thumbnail intact) |
| Lost-response replay (`LOSE_FILES=1 LOSE_RECORDS=1`) | Passed: 1 record, 1 file, exact SHA-256, 4 idempotent requests (`created/lost` → `repeated/sent` for file and record) | Passed: 1 record, 1 file, exact SHA-256, 4 idempotent requests (`created/lost` → `repeated/sent` for file and record) |

**Android camera resume caveat observed on emulator:** Returning from `com.android.camera2` to Chrome left the Flutter Web canvas visually blank white (WebGL surface lost / not repainted on activity resume under software `ANGLE_OPENGLES`/SwiftShader), although the Dart app, DOM semantics tree, form state, attached photo, and OPFS save remained live underneath and visual rendering recovered cleanly after reload/restart. Recheck this on a physical Android phone with a hardware GPU before M2 and ensure production handles WebGL context-loss / visibility resume cleanly.

## Limits

- **Physical phones are still untested.** Emulator validation above proves iOS 27.2 Safari and Android 17 Chrome OPFS persistence, offline restart, and idempotent replay, but real-phone memory pressure (OS killing the browser tab while the camera is open), hardware GPU resume, battery, and long-term Safari eviction still need physical-device checks.
- Playwright's WebKit on Linux is not Safari. Its storage backend, quota and eviction can differ, including Safari's removal of data from sites left unused.
- Eviction, private browsing, installed PWAs, background sync, power loss and long-term storage are untested. Persistent storage was never requested. In an early probe, Firefox waited on a permission prompt for it.
- Chromium did not apply its test quota to IndexedDB, so the IndexedDB failures are injected into Drift's worker.
- The server has no authentication and the app has one form. HEIC photos, compression, PDFs, several files per entry and account isolation are out of scope.
- Query times come from a busy desktop. Expect phones to be slower.
