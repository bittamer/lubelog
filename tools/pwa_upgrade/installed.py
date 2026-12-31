"""One phone with Odometrix installed, whose browser can be closed and opened again."""

import os
import re
from collections.abc import Callable
from pathlib import Path
from urllib.parse import urlsplit

from phone import ORIGIN, Phone, add_account, eventually
from playwright.sync_api import Playwright, Response
from test_capture import KEPT
from test_vehicles import add_through_api

REHEARSAL = Path(os.environ["ODX_REHEARSAL"])
# The compiled app and the version of its tables name a release without asking it. SQLite keeps
# user_version at byte 60 of the file.
BUILD = "async () => (await caches.keys()).filter(key => key.startsWith('odx-shell-')).sort()"
SCHEMA = """async () => {
  const walk = async folder => {
    for await (const [name, entry] of folder.entries()) {
      if (entry.kind === 'directory') {
        const found = await walk(entry);
        if (found) return found;
      } else {
        const bytes = await (await entry.getFile()).slice(0, 64).arrayBuffer();
        if (new TextDecoder().decode(bytes.slice(0, 15)) === 'SQLite format 3')
          return new DataView(bytes).getUint32(60);
      }
    }
  };
  // SQLite can change a file between getFile() and arrayBuffer(), invalidating the snapshot.
  const root = await navigator.storage.getDirectory();
  for (let attempt = 0; ; attempt++) {
    try {
      return await walk(root);
    } catch (error) {
      if (attempt >= 20 || !['NotReadableError', 'NotFoundError'].includes(error.name)) throw error;
      await new Promise(resolve => setTimeout(resolve, 100));
    }
  }
}"""


class InstalledApp(Phone):
    def __init__(
        self,
        playwright: Playwright,
        home: Path,
        username: str,
        slot: Callable[[], Callable[[], None]],
    ) -> None:
        self._playwright, self._home, self._slot = playwright, home, slot
        self._release: Callable[[], None] | None = None
        self.console, self.foreign = [], []
        self.refusals_expected, self.username, self.vehicle = True, username, ""
        # What this run of the browser sent and got: method, client ID and status.
        self.answers: list[tuple[str, str, int]] = []
        self.errors: list[str] = []

    def start(self) -> None:
        """Start the browser on the profile, wherever it was left."""
        self._release = self._slot()
        self._home.mkdir(exist_ok=True)
        # Installing an app also writes launchers. They belong in this home, not on the desktop.
        isolated = {
            "HOME": str(self._home),
            "XDG_CONFIG_HOME": str(self._home / "config"),
            "XDG_DATA_HOME": str(self._home / "data"),
            "XDG_CACHE_HOME": str(self._home / "cache"),
        }
        self.context = self._playwright.chromium.launch_persistent_context(
            self._home / "profile",
            executable_path=os.environ.get("CHROMIUM_PATH"),
            channel=None if "CHROMIUM_PATH" in os.environ else "chromium",
            env={**os.environ, **isolated},
            viewport={"width": 393, "height": 852},
            device_scale_factor=2,
            is_mobile=True,
            has_touch=True,
            color_scheme="dark",
        )
        # Matches nothing, and keeps interception on. See new_phone in tools/e2e/conftest.py.
        self.context.route(re.compile("^nothing:"), lambda route: route.abort())
        self.answers, self.errors = [], []
        self.context.on("request", self.on_request)
        self.context.on("response", self._note)
        self.context.on("weberror", lambda error: self.errors.append(str(error.error)))
        self.page = self.context.pages[0]

    def _note(self, response: Response) -> None:
        request = response.request
        if request.method == "PUT":
            self.answers.append(("PUT", request.url.rstrip("/").split("/")[-1], response.status))
        elif request.method == "POST" and "/records/" in request.url:
            client_id = request.post_data_json["client_id"]
            self.answers.append(("POST", client_id, response.status))

    def close(self) -> None:
        if self._release is None:
            return
        errors, foreign = self.errors, self.foreign
        self.context.close()
        self._release()
        self._release = None
        assert (errors, foreign) == ([], [])

    def install(self) -> None:
        self.start()
        add_account(self.username)
        self.open("/")
        self.sign_in()
        self.vehicle = add_through_api(self, "XSR 155", "motorcycle", "combustion")
        # The offline launch needs the shell, and the installed app starts from it.
        needed = ("sqlite3.", "drift_worker.", "main.dart", "wasm")
        eventually(lambda: all(name in self.page.evaluate(KEPT) for name in needed), 60)
        devtools = self.context.new_cdp_session(self.page)
        assert devtools.send("Page.getInstallabilityErrors") == {"installabilityErrors": []}
        devtools.send("PWA.install", {"manifestId": f"{ORIGIN}/"})
        self.launch()

    def launch(self) -> None:
        """Open the installed app the way its icon does."""
        devtools = self.context.new_cdp_session(self.page)
        with self.context.expect_page() as opened:
            devtools.send("PWA.launch", {"manifestId": f"{ORIGIN}/"})
        for page in self.context.pages:
            if page != opened.value:
                page.close()
        self.page = opened.value
        self.ready()

    def relaunch(self) -> None:
        self.start()
        self.launch()

    def builds(self) -> list[str]:
        found: list[str] = self.page.evaluate(BUILD)
        return found

    def schema(self) -> int:
        found: int = self.page.evaluate(SCHEMA)
        return found

    def runs(self) -> str:
        """The compiled app this page really loaded."""
        script = "performance.getEntriesByType('resource').map(entry => entry.name)"
        names = [urlsplit(name).path for name in self.page.evaluate(script)]
        return next(name for name in names if re.search(r"/main\.dart\.", name))
