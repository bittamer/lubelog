"""Look for the files that legacy records name, and tell which of them could be attached."""

import os
from collections.abc import Iterator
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
        named = {
            self._path(location).resolve()
            for location in self._known
            if self._known[location]
            in {FileState.READY, FileState.UNSUPPORTED, FileState.TOO_LARGE}
        }
        return sum(path.resolve() not in named for path in self.present())

    def present(self) -> Iterator[Path]:
        """Every file in the two folders, whether or not a record names it."""
        root = self.root.resolve()
        for folder in FOLDERS:
            if not (self.root / folder).is_symlink():
                for path in sorted((self.root / folder).rglob("*")):
                    # False without permission to look.
                    if os.path.isfile(path) and path.resolve().is_relative_to(root):
                        yield path

    def skipped(self) -> Iterator[tuple[str, str]]:
        """What present() passes over in the two folders, and why."""
        root = self.root.resolve()

        def told(path: str | Path, reason: str) -> tuple[str, str]:
            return f"/{Path(path).relative_to(self.root)}", reason

        for folder in FOLDERS:
            top = self.root / folder
            if top.is_symlink():
                yield told(top, "is a link to a directory, which is not followed")
                continue
            closed: list[OSError] = []
            for parent, directories, names in os.walk(top, onerror=closed.append):
                for name in sorted(directories):
                    if os.path.islink(os.path.join(parent, name)):
                        path = os.path.join(parent, name)
                        yield told(path, "is a link to a directory, which is not followed")
                for name in sorted(names):
                    file = Path(parent, name)
                    if not os.path.isfile(file):
                        yield told(file, "leads nowhere or cannot be read")
                    elif not file.resolve().is_relative_to(root):
                        yield told(file, "leads outside the media directory")
            for error in closed:
                if not isinstance(error, FileNotFoundError):  # An installation can lack a folder.
                    yield told(error.filename, "is a directory that cannot be read")

    def locate(self, location: str) -> Path:
        """Where a file really is. Only for one that state() found."""
        return self._path(location).resolve()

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
