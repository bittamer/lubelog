# M0 dashboard results

28 December 2026, for [issue #2](https://github.com/bittamer/lubelog/issues/2). [README.md](README.md) has the reproduction steps.

## Recommendation

**Go ahead with Flutter Web for the dashboard, on condition that it passes on a real Android phone and a real iPhone before M1 architecture is settled.** The design carries over faithfully, installs, opens offline and holds close to 60 fps under a simulated slow CPU. No phone or emulator was available, so nothing here proves performance on one.

The iPhone is the main risk. Safari gets Flutter's slower path by default, dart2js with CanvasKit. In Chromium that path took twice as long to open warm and dropped more frames.

## Acceptance criteria

| Criterion | Status |
| --- | --- |
| Browser and installed launches on Android Chrome and iOS Safari, cold and warm | **Not met.** Measured in desktop Chromium instead. Device steps are in the README. |
| Themes, reduced motion, narrow layouts, transitions, rendering and recommendation | **Met in desktop engines.** Unverified on phones. |
| Compact Signal orange study, both themes, phone width | **Met**, with the changes listed under Design. |
| Local results and limitations | **Met** by this document and [evidence](evidence/). |

### Devices tried

| Target | Result |
| --- | --- |
| Android emulator | `T3_Pixel` failed to boot twice and `Medium_Phone_API_37.0` once through the T3 device tool, with "Failed while waiting for … to come online". The tool also reported that Java is missing. The cause is unconfirmed. |
| Physical Android | None connected. |
| iOS Simulator | Unavailable. It needs macOS with Xcode. |
| Desktop Chromium 155 | Loads, rendering, a real PWA install, behaviour and layout. |
| WebKit 27.2 and Firefox 162 | Playwright's Linux builds. Behaviour and appearance only. Neither is a substitute for Safari on iOS. |

## Load time

Median time until the dashboard is visible. The phone-like profile slows the main thread 4x and uses DevTools' Fast 4G, about 8 Mbps with 165 ms latency. Warm loads come from the service worker.

| Profile | Renderer | Cold | Warm | Download |
| --- | --- | --- | --- | --- |
| Phone-like | dart2wasm, Skwasm | 3.9 s | 1.0 s | 2.1 MB |
| Phone-like | dart2js, CanvasKit | 4.3 s | 1.9 s | 2.5 MB |
| Desktop | dart2wasm, Skwasm | 0.38 s | 0.38 s | 2.1 MB |
| Desktop | dart2js, CanvasKit | 0.54 s | 0.54 s | 2.5 MB |

The loading screen appeared after 0.2 s on the cold phone-like load. WebKit needs a larger CanvasKit file and downloaded 3.7 MB with gzip. Expect less over HTTPS, where Safari accepts Brotli.

**Browser against installed**, desktop Chromium without slowdown, five runs each:

| Launch | Cold | Warm |
| --- | --- | --- |
| Browser tab | 0.32 s | 0.32 s |
| Installed, own window | 0.34 s | 0.32 s |

Installing made no measurable difference to load time here. Chromium reported no installability errors. These times start at navigation, so they leave out the time an operating system takes to start the browser.

## Rendering

Radeon 780M, 393 x 852 at 2.75x, main thread slowed 4x. Late frames took over 1.5 display intervals.

| Interaction | Skwasm, threaded | Skwasm, one thread | CanvasKit |
| --- | --- | --- | --- |
| Scroll overview | 60 fps, 0 late | 59 fps, 6 late | 56 fps, 18 late |
| Scroll vehicle | 60 fps, 0 late | 60 fps, 0 late | 60 fps, 0 late |
| Change month | 60 fps, 0 late | 58 fps, 4 late | 52 fps, 13 late |
| Open sheet | 60 fps, 0 late | 60 fps, 0 late | 57 fps, 8 late |
| Switch vehicle | 57 fps, 8 late | 50 fps, 17 late | 42 fps, 19 late |
| Change theme | 58 fps, 2 late | 52 fps, 4 late | 50 fps, 4 late |

Switching vehicle is the weakest interaction. It builds a whole dashboard in one frame, up to 62 ms threaded and 104 ms with CanvasKit. The slowdown covers the main thread only. The GPU and Skwasm's render thread ran at full desktop speed, so a phone may do worse.

Another job was using this computer. The scripts waited for idle moments and kept the attempts with the most idle CPU, without looking at the timings. Host idle was at least 71% in every kept run. See [measurements.json](evidence/measurements.json). The timings are from commit `a4686e8`. Later changes resized two silhouettes, corrected labels and the spending note, and added a gzip fallback to the test server.

## Findings for M1

1. **Serve both renderers.** Flutter picks Skwasm on Chromium and CanvasKit on Safari and Firefox. Add the `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp` headers for the threaded version. Avoid duplicate headers. See the [Pocket ID isolation check](../offline/README.md#integration-check-with-4).
2. **Don't hide the loading screen on `flutter-first-frame` alone.** With threaded Skwasm it fired about 280 ms before anything was visible at a 6x slowdown, leaving a blank page. [boot.js](web/boot.js) waits for pixels instead.
3. **Handle failed downloads yourself.** On the dart2js path, Flutter's loader never reports a failed script, so the loading screen would stay forever.
4. **Keep every request on our origin.** Use `--no-web-resources-cdn`. Flutter also fetches Roboto and fallback fonts from Google unless told otherwise. The prototype blocks both, so notes in scripts Barlow lacks will show missing glyphs. Production needs self-hosted fallback fonts.
5. **Write our own service worker.** The prototype stores only the renderer the browser used. Production still needs versioned renderer paths, because `--web-content-hash` leaves those files unhashed and an update could mix versions. It also needs a storage-eviction plan.
6. **Split the vehicle switch** across frames, or keep the next dashboard ready.

## Design

Compare the study and the prototype for the [overview](evidence/screens/overview-study-vs-flutter.webp) and [vehicle](evidence/screens/vehicle-study-vs-flutter.webp). The silhouettes, icons and wordmark are generated from the study. WebKit's output differs from Chromium's by under 0.3% RMS.

The comparison images predate the final vehicle wording correction. See the reviewed
[light](test/goldens/vehicle-light.png) and [dark](test/goldens/vehicle-dark.png)
screens for the “Recorded spending” tile and its coverage note. All nine Chromium
checks passed again after this change.

Changes required by [the approved corrections](../../docs/analytics.md):

- Headlines read "Recorded spending" and "Recorded cost/km", with covered dates.
- Comparisons use 1–28 November instead of the full month, so percentages differ from the study. The November part-month figures are new synthetic data.
- Overdue work moved above the gauge and links to Care.
- The dial says "Day 28 of 31".
- The current total isn't repeated above the chart. That slot shows the July to November average.

My choices, for you to accept or reject:

- All three vehicles open. The study drew only the XSR 155.
- Below 380 px the gauge label drops its dates. On narrower phones the vehicle table drops silhouettes (372 px and below), then arrows (322 px), then the odometer (297 px).
- Text buttons use the darker action orange. White on the light theme's accent is 4.3:1, short of the 4.5:1 needed for text. The Add icon keeps the accent.
- A sparse fixture shows two services with a next due date, and a load error shows no totals. See [both](evidence/screens/sparse-and-error.webp).

More screens: [overview at 280 to 430 px](evidence/screens/overview-280-320-360-430.webp), [vehicle at 280 to 430 px](evidence/screens/vehicle-280-320-360-430.webp), [sheets](evidence/screens/sheets.webp), [other vehicles](evidence/screens/other-vehicles.webp), [landscape and tablet](evidence/screens/landscape-and-tablet.webp), [WebKit](evidence/screens/webkit.webp).

## Verification

- `tool/check.sh`: format and analysis clean, 52 tests pass. They cover totals, corrections, themes, reduced motion, Back and Escape, keyboard use, contrast, four goldens, and overflow at seven widths and three text sizes.
- `tool/e2e.mjs`: 9 of 9 [browser checks](evidence/browser-checks.txt) pass in each of Chromium, WebKit and Firefox, including offline launch and no third-party requests.
- `tool/shots.mjs`: 29 scenes without console errors or blank captures.

## Not tested

- Real phones: launch from the home screen, touch and scroll feel, heat, memory, battery, safe areas, the back gesture and outdoor legibility.
- Whether iOS keeps the offline files over time.
- VoiceOver and TalkBack. Flutter builds its accessibility tree only after the user turns it on through a hidden button. The browser checks use that tree.
- Whether browser text-size settings reach Flutter. Large text was tested in widget tests only.
- Vehicle photos, which the prototype leaves out.
