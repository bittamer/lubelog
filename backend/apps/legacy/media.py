"""Look for the files that legacy records name, and tell which of them could be attached."""

import os
from dataclasses import dataclass, field
from enum import StrEnum
from pathlib import Path

from PIL import Image

from apps.attachments.files import looks_like_pdf
from apps.vehicles.photos import FORMATS, MAX_PIXELS

FOLDERS = ("images", "documents")


class FileState(StrEnum):
    READY = "ready"
    MISSING = "missing"
    UNSUPPORTED = "unsupported"  # Neither a PDF nor a photo the app can show.
    TOO_LARGE = "too_large"
    UNREADABLE = "unreadable"
    OUTSIDE = "outside"  # The path leaves the media directory, so nothing looks there.
    LINK = "link"  # An address on the web. Nothing is downloaded.


@dataclass
class Media:
    """The legacy data directory with images/ and documents/. Files are only ever read."""

    root: Path
    max_bytes: int
    _known: dict[str, FileState] = field(default_factory=dict)

    def state(self, location: str) -> FileState:
        if location not in self._known:
            self._known[location] = self._look(location)
        return self._known[location]

    def read(self, location: str) -> bytes:
        """The whole file. Only for one that is ready, and it can still have changed since."""
        path = self._path(location).resolve()
        if not path.is_relative_to(self.root.resolve()):
            raise PermissionError(f"{location} leaves the media directory.")
        return path.read_bytes()

    def reject(self, location: str, state: FileState) -> None:
        """Remember what only a closer look could tell, such as a photo that breaks off."""
        self._known[location] = state

    def unreferenced(self) -> int:
        """How many files nothing asked about. Call it after state() for every location."""
        root = self.root.resolve()
        named = {
            self._path(location).resolve()
            for location in self._known
            if self._known[location]
            in {FileState.READY, FileState.UNSUPPORTED, FileState.TOO_LARGE}
        }
        return sum(
            os.path.isfile(path)
            and path.resolve().is_relative_to(root)
            and path.resolve() not in named  # False without permission.
            for folder in FOLDERS
            if not (self.root / folder).is_symlink()
            for path in (self.root / folder).rglob("*")
        )

    def _path(self, location: str) -> Path:
        return self.root / location.replace("\\", "/").lstrip("/")

    def _look(self, location: str) -> FileState:
        if "://" in location:
            return FileState.LINK
        if "\0" in location:
            return FileState.MISSING
        try:
            path = self._path(location).resolve()
            if not path.is_relative_to(self.root.resolve()):
                return FileState.OUTSIDE
            if not path.is_file():
                return FileState.MISSING
            if path.stat().st_size > self.max_bytes:
                return FileState.TOO_LARGE
            return _kind(path)
        except (OSError, RuntimeError):  # A circle of symbolic links is a RuntimeError.
            return FileState.UNREADABLE


def _kind(path: Path) -> FileState:
    with path.open("rb") as stream:
        if looks_like_pdf(stream.read(64)):
            return FileState.READY
        stream.seek(0)
        try:
            with Image.open(stream, formats=FORMATS) as image:
                width, height = image.size
        except Image.DecompressionBombError:
            return FileState.TOO_LARGE
        except Exception:  # Pillow raises many kinds for damaged files.
            return FileState.UNSUPPORTED
    return FileState.TOO_LARGE if width * height > MAX_PIXELS else FileState.READY
