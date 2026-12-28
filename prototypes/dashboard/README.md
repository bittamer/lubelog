# Dashboard prototype (M0)

A disposable Flutter Web build of the [approved compact Signal orange study](../../docs/design/odometrix-signal.html), for [issue #2](https://github.com/bittamer/lubelog/issues/2). It answers one question: can an installed Flutter web app deliver this dashboard on phones? See [RESULTS.md](RESULTS.md) for the answer.

All data is synthetic. Don't build the production app on top of this code.

## Run it

Needs Flutter 3.50.2 and Node 22 or later. There are no other packages to install.

```sh
tool/build.sh              # release build, both renderers, no CDN
node tool/serve.mjs        # http://localhost:8080
```

The settings icon in the header switches theme, motion and fixtures, and runs **Measure this device**. You can also set the state in the address:

| Parameter | Values |
| --- | --- |
| `theme` | `system`, `light`, `dark` |
| `motion` | `system`, `reduced` |
| `vehicle` | `avanza`, `xsr`, `vario` |
| `data` | `full`, `sparse` (two services, no readings), `failed` (load error) |
| `renderer` | `canvaskit` forces the path Safari and Firefox get |
| `wasm=1` | lets Safari and Firefox try dart2wasm |
| `nosw` | skips the service worker |
| `check=1` | starts the rendering measurement after two seconds |

## Test on real phones

Installing and offline launch need a secure origin, which means HTTPS or `localhost`. Start the server with a log first. Each load and each measurement adds a line to it.

```sh
node tool/serve.mjs --log evidence/phones.jsonl
```

**Android Chrome.** Connect over USB, run `adb reverse tcp:8080 tcp:8080`, then open `http://localhost:8080` on the phone. Installing from Chrome's menu asks Google to package the app, which sends it the manifest name, icons and address. The manifest uses a neutral name for that reason.

**iPhone Safari.** Put a private HTTPS address in front of port 8080, for example with `tailscale serve`. Open it in Safari, then Share, Add to Home Screen.

On each phone:

1. Open the page in a fresh private tab for a cold browser load. Reload it for a warm one.
2. Install it, force-quit it and open it from the home screen. Repeat for a warm launch.
3. Turn on airplane mode and open it again.
4. Run **Measure this device** in the browser and in the installed app. Keep the screen on.
5. Change the system theme and the reduced-motion setting while the app is open.
6. Check the safe areas around the status bar and home indicator, the back gesture with a sheet open, and legibility outdoors.

## Reproduce the evidence

```sh
tool/check.sh                                              # format, analyze, tests and goldens
node tool/e2e.mjs http://localhost:8080                    # behaviour in Chromium
node tool/shots.mjs http://localhost:8080 /tmp/screens     # 29 scenes
node tool/measure.mjs load http://localhost:8080
node tool/measure.mjs install http://localhost:8080
node tool/serve.mjs --port 8081 --no-isolation &           # single-threaded Skwasm
node tool/measure.mjs render http://localhost:8080 http://localhost:8081
```

The browser scripts use an existing Playwright. Set `PLAYWRIGHT` to the directory holding its `node_modules` and `CHROMIUM` to a browser binary if the defaults in [tool/browser.mjs](tool/browser.mjs) don't match. WebKit and Firefox ran in Playwright's container:

```sh
docker run --rm --init --ipc=host --network host --user "$(id -u):$(id -g)" -e HOME=/tmp \
  -e ENGINE=webkit -e PLAYWRIGHT=/pw -v <playwright-dir>:/pw:ro -v "$PWD/tool:/tool:ro" \
  mcr.microsoft.com/playwright:v1.66.1-noble node /tool/e2e.mjs http://localhost:8080
```

Timing runs wait for an idle CPU and discard runs that other work disturbed. Close other heavy jobs first or they will take several attempts.

Regenerate the drawings after a change to the study with `python3 -I tool/gen_art.py ../../docs/design/odometrix-signal.html > lib/art_data.g.dart`, then `dart format lib`. Barlow is licensed under the [SIL Open Font License](assets/fonts/OFL.txt).
