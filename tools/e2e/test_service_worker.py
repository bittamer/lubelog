"""Release two builds in a row from a small local server, using the real boot.js and sw.js.

The Compose test has one image, so it cannot show an update. Here Flutter is a script that only
reports its first frame and names its build.
"""

import json
import re
import threading
from collections.abc import Iterator
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest
from phone import eventually
from playwright.sync_api import Browser, Page, expect

WEB = Path(__file__).resolve().parents[2] / "frontend" / "web"
TYPES = {"js": "text/javascript", "json": "application/json", "wasm": "application/wasm"}


def release(number: int) -> dict[str, str]:
    """The files tools/build-web.sh would leave behind, reduced to what matters here."""
    boot, app = f"boot.js?v={number:012}", f"main.dart.{number:08}.js"
    renderer = f"canvaskit-{number:040}/skwasm.wasm"
    start = f"""
      const load = file => fetch(file).then(response => response.text());
      Promise.all([load('{app}'), load('{renderer}')]).then(([name]) => {{
        document.title = name;
        dispatchEvent(new Event('flutter-first-frame'));
      }});"""
    index = (WEB / "index.html").read_text().replace("$FLUTTER_BASE_HREF", "/")
    index = index.replace('src="boot.js"', f'src="{boot}"')
    index = index.replace(
        'src="flutter_bootstrap.js"', f'src="flutter_bootstrap.js?v={number:012}"'
    )
    files = {
        "": index,
        boot: (WEB / "boot.js").read_text(),
        f"flutter_bootstrap.js?v={number:012}": start,
        app: f"build {number}",
        renderer: "",
        f"canvaskit-{number:040}/canvaskit.wasm": "",
        "manifest.json": (WEB / "manifest.json").read_text(),
    }
    names = json.dumps(list(files))[1:-1]
    worker = (WEB / "sw.js").read_text()
    worker = worker.replace("'__FILES__'", names).replace("__BUILD__", str(number))
    return files | {"sw.js": worker}


class Site:
    def __init__(self) -> None:
        self.files: dict[str, str] = {}
        site = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:
                name = self.path.removeprefix("/")
                body = site.files.get(name)
                if body is None and "." not in name:
                    body = site.files.get("")
                self.send_response(404 if body is None else 200)
                self.send_header(
                    "Content-Type", TYPES.get(name.split("?")[0].split(".")[-1], "text/html")
                )
                self.send_header("Cache-Control", "no-cache")
                self.end_headers()
                self.wfile.write((body or "").encode())

            def log_message(self, *_: object) -> None:
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.origin = f"http://localhost:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def stop(self) -> None:
        self.server.shutdown()
        self.server.server_close()


@pytest.fixture
def site() -> Iterator[Site]:
    site = Site()
    yield site
    site.stop()


CACHES = "async () => (await caches.keys()).join()"
FILES = """async key =>
  (await (await caches.open(key)).keys()).map(request => request.url)"""


def settled(page: Page, number: int) -> None:
    """Wait until only this build is kept, with the app and the renderer in use."""
    cache = f"odx-shell-{number}"

    def done() -> bool:
        if page.evaluate(CACHES) != cache:
            return False
        files = " ".join(page.evaluate(FILES, cache))
        return "main.dart" in files and "skwasm.wasm" in files

    eventually(done)


def test_an_update_replaces_the_whole_build_and_opens_offline(browser: Browser, site: Site) -> None:
    page = browser.new_context().new_page()
    site.files = release(1)
    page.goto(site.origin)
    expect(page).to_have_title("build 1")
    settled(page, 1)

    # Online, the new release shows at once. Its worker then takes over in the background.
    site.files = release(2)
    page.reload()
    expect(page).to_have_title("build 2")
    settled(page, 2)
    kept = page.evaluate(FILES, "odx-shell-2")
    assert not any(re.search(r"0001\b|/canvaskit\.wasm", file) for file in kept)

    # The server is really gone, and a page never visited before still opens.
    site.stop()
    page.goto(f"{site.origin}/care")
    expect(page).to_have_title("build 2")
    page.context.close()


def test_a_worker_that_was_faster_than_the_app_still_takes_over(
    browser: Browser, site: Site
) -> None:
    page = browser.new_context().new_page()
    site.files = release(1)
    page.goto(site.origin)
    settled(page, 1)

    # The browser looks for a new worker by itself on every launch. On a slow phone it has begun, or
    # is done, before the app starts and asks.
    for number, state in ((2, "installing"), (3, "waiting")):
        site.files = release(number)
        start = next(name for name in site.files if name.startswith("flutter_bootstrap.js"))
        slow = f"""
          navigator.serviceWorker.getRegistration().then(async registration => {{
            await registration.update();
            while (!registration.{state}) await new Promise(done => setTimeout(done, 5));
          }}).then(() => {{ {site.files[start]} }});"""
        site.files = site.files | {start: slow}
        page.reload()
        expect(page).to_have_title(f"build {number}")
        settled(page, number)
    page.context.close()


def test_a_broken_release_keeps_the_working_one(browser: Browser, site: Site) -> None:
    page = browser.new_context().new_page()
    site.files = release(1)
    page.goto(site.origin)
    settled(page, 1)

    site.files = release(1) | {"sw.js": release(2)["sw.js"]}  # The files it lists are missing.
    page.evaluate(
        """async () => {
          const registration = await navigator.serviceWorker.getRegistration();
          await registration.update();
          const worker = registration.installing;
          await new Promise(done => worker ? worker.addEventListener('statechange', done) : done());
        }"""
    )
    site.stop()
    page.goto(site.origin)
    expect(page).to_have_title("build 1")
    page.context.close()


def test_a_server_that_hangs_does_not_hold_up_the_app(browser: Browser, site: Site) -> None:
    page = browser.new_context().new_page()
    site.files = release(1)
    page.goto(site.origin)
    settled(page, 1)
    waiting = threading.Event()

    class Stuck(dict[str, str]):
        def get(self, *_: object) -> None:  # type: ignore[override]
            waiting.wait(20)

    site.files = Stuck()
    try:
        page.goto(site.origin, timeout=10_000)
        expect(page).to_have_title("build 1")
    finally:
        waiting.set()
        page.context.close()


def test_server_pages_and_api_answers_pass_through(browser: Browser, site: Site) -> None:
    page = browser.new_context().new_page()
    pages = [
        "admin/",
        "auth/callback?code=c&state=s",
        "auth/provider-logout",
        "signed-out?state=s",
        "print/garages/x/history/",
    ]
    site.files = release(1) | {name: f"<title>{name}</title>" for name in pages}
    site.files["api/v1/me.json"] = "{}"
    page.goto(site.origin)
    settled(page, 1)
    for name in pages:
        page.goto(f"{site.origin}/{name}")
        expect(page).to_have_title(name)
    assert page.evaluate("fetch('/api/v1/me.json').then(r => r.text())") == "{}"
    assert not any("/api/" in file for file in page.evaluate(FILES, "odx-shell-1"))
