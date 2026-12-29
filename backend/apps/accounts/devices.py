"""A short name for a browser, so its owner can recognize it in a list."""

import re

# The first match wins. Many browsers also claim to be Chrome or Safari, so those come last.
_BROWSERS = (
    ("Edge", r"Edg(?:e|A|iOS)?/"),
    ("Opera", r"OPR/|OPiOS/"),
    ("Samsung Internet", r"SamsungBrowser/"),
    ("Firefox", r"Firefox/|FxiOS/"),
    ("Chrome", r"Chrome/|CriOS/|Chromium/"),
    ("Safari", r"Version/[\d.]+ .*Safari/"),
)
_SYSTEMS = (
    ("iPhone", r"iPhone"),
    ("iPad", r"iPad"),
    ("Android", r"Android"),
    ("Windows", r"Windows NT"),
    ("Chromebook", r"CrOS"),
    ("Mac", r"Macintosh"),
    ("Linux", r"Linux|X11"),
)


def label(user_agent: str) -> str:
    """ "Chrome on Android", as much of it as is known. Nothing else from the header is kept."""

    def first(names: tuple[tuple[str, str], ...]) -> str:
        return next((name for name, pattern in names if re.search(pattern, user_agent[:512])), "")

    return " on ".join(part for part in (first(_BROWSERS), first(_SYSTEMS)) if part)
