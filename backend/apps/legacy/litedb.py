"""Read a LiteDB 5 file without LiteDB, which may write to whatever it opens.

Nothing here can write: the file and its log are read into memory once and then left alone. The
layout follows LiteDB 5.0.17, the version the legacy application ships. See
docs/adr/0040-read-legacy-sources-directly.md.

A file consists of pages of 8 KiB. Each collection has a page that names its indexes. The index on
_id is a linked list of nodes, and each node points to the blocks that hold one BSON document.
Changes that were not merged yet lie beside it in a log, as whole pages that replace older ones.
"""

import struct
from collections.abc import Collection
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any
from uuid import UUID

PAGE = 8192
_VERSION = 8
_HEADER, _COLLECTION, _INDEX, _DATA = 1, 2, 3, 4
_MAGIC = b"** This is a LiteDB file **"
_EPOCH = datetime(1970, 1, 1, tzinfo=UTC)
_LATEST = datetime.max.replace(tzinfo=UTC)
_LATEST_MS = 253_402_300_800_000  # LiteDB writes DateTime.MaxValue one millisecond late.

Document = dict[str, Any]
Address = tuple[int, int]


class LiteDbError(Exception):
    """The file cannot be read completely. The message is for the operator."""


class LiteDb:
    """One moment of a database."""

    def __init__(self, data: bytes, log: bytes = b"") -> None:
        if data[:1] == b"\x01":
            raise LiteDbError("The LiteDB file is encrypted. Save it without a password first.")
        if data[32:59] != _MAGIC or data[59] != _VERSION:
            raise LiteDbError("This is not a LiteDB 5 file.")
        self._data = memoryview(data)
        self._newer = _confirmed_pages(memoryview(log))
        try:
            names = _Bson(self._page(0, _HEADER)[192:]).document()
            self._collections = {name.lower(): int(page) for name, page in names.items()}
        except _MALFORMED as error:
            raise _damaged() from error

    @classmethod
    def open(cls, path: Path) -> "LiteDb":
        """Read the database and its log. Refuses if either changes meanwhile."""
        log = path.with_name(f"{path.stem}-log{path.suffix}")
        try:
            before = _state(path), _state(log)
            if before[0] is None:
                raise LiteDbError(f"{path} does not exist.")
            data = path.read_bytes()
            changes = log.read_bytes() if before[1] else b""
            after = _state(path), _state(log)
        except OSError as error:
            raise LiteDbError(f"Could not read {path}: {error.strerror}.") from error
        if before != after:
            raise LiteDbError(
                "The LiteDB file changed while it was read. Stop the legacy application, or use "
                "a copy of its data directory."
            )
        return cls(data, changes)

    @property
    def collections(self) -> Collection[str]:
        return self._collections.keys()

    def count(self, collection: str) -> int:
        """How many documents there are, without opening any of them."""
        try:
            return len(self._addresses(collection))
        except _MALFORMED as error:
            raise _damaged() from error

    def documents(self, collection: str, fields: Collection[str] | None = None) -> list[Document]:
        """Every document in the order of its _id. With fields, all others are skipped unread."""
        try:
            return [
                _Bson(self._content(address)).document(fields)
                for address in self._addresses(collection)
            ]
        except _MALFORMED as error:
            raise _damaged() from error

    def _page(self, number: int, kind: int) -> memoryview:
        page = self._newer.get(number)
        if page is None:
            page = self._data[number * PAGE : (number + 1) * PAGE]
        if len(page) != PAGE or _u32(page, 0) != number or page[4] != kind:
            raise ValueError("unexpected page")
        return page

    def _segment(self, address: Address, kind: int) -> memoryview:
        """What a slot of a page points to. The slots are listed backwards from the page's end."""
        number, slot = address
        page = self._page(number, kind)
        length, position = struct.unpack_from("<HH", page, PAGE - (slot + 1) * 4)
        if position < 32 or length == 0 or position + length > PAGE:
            raise ValueError("unexpected slot")
        return page[position : position + length]

    def _addresses(self, collection: str) -> list[Address]:
        """Where each document begins, in the order of the index on _id."""
        if collection not in self._collections:
            return []
        number = self._collections[collection]
        head, tail = self._primary_index(self._page(number, _COLLECTION))
        found: list[Address] = []
        seen = {head}
        node = _address(self._segment(head, _INDEX), 17)
        while node != tail:
            if node in seen:
                raise ValueError("circular index")
            seen.add(node)
            segment = self._segment(node, _INDEX)
            found.append(_address(segment, 2))
            node = _address(segment, 17)  # The next node on the lowest level, which has them all.
        if len(found) != self._stored(number):
            raise ValueError("the index misses documents")
        return found

    @staticmethod
    def _primary_index(page: memoryview) -> tuple[Address, Address]:
        reader = _Bson(page[97:])
        for _ in range(page[96]):
            reader.take(2)
            name = reader.name()
            reader.name()
            reader.take(1)
            ends = reader.take(10)
            reader.take(5)
            if name == "_id":
                return _address(ends, 0), _address(ends, 5)
        raise ValueError("no index on _id")

    def _stored(self, collection: int) -> int:
        """How many documents the data pages hold, as a check on the index."""
        count = 0
        last = max(len(self._data) // PAGE, max(self._newer, default=0) + 1)
        for number in range(last):
            page = self._newer.get(number, self._data[number * PAGE : (number + 1) * PAGE])
            if len(page) == PAGE and page[4] == _DATA and _u32(page, 19) == collection:
                for slot in range(page[30] + 1 if page[30] != 0xFF else 0):
                    position = struct.unpack_from("<H", page, PAGE - (slot + 1) * 4 + 2)[0]
                    count += position != 0 and not page[position]
        return count

    def _content(self, address: Address) -> memoryview:
        parts = bytearray()
        seen: set[Address] = set()
        while address[0] != 0xFFFFFFFF:
            if address in seen:
                raise ValueError("circular document")
            seen.add(address)
            block = self._segment(address, _DATA)
            parts += block[6:]
            address = _address(block, 1)
        return memoryview(bytes(parts))


class _Bson:
    """A position in BSON as LiteDB writes it."""

    def __init__(self, buffer: memoryview) -> None:
        self._buffer = buffer
        self._at = 0

    def take(self, count: int) -> memoryview:
        if count < 0 or self._at + count > len(self._buffer):
            raise ValueError("value reaches past its end")
        self._at += count
        return self._buffer[self._at - count : self._at]

    def name(self) -> str:
        start = self._at
        while self.take(1)[0]:
            pass
        return str(self._buffer[start : self._at - 1], "utf-8")

    def document(self, fields: Collection[str] | None = None) -> Document:
        end = self._at + self._length()
        found = {}
        while self._at < end - 1:
            kind = self.take(1)[0]
            name = self.name()
            if fields is None or name in fields:
                found[name] = self._value(kind)
            else:
                self._skip(kind)
        self.take(1)
        return found

    def _length(self) -> int:
        length: int = struct.unpack("<i", self.take(4))[0]
        self._at -= 4
        self.take(length)  # It has to fit.
        self._at -= length - 4
        return length - 4

    def _skip(self, kind: int) -> None:
        if kind in _SIZES:
            self.take(_SIZES[kind])
            return
        length = struct.unpack("<i", self.take(4))[0]
        # Text counts only itself, binary data not its type, and nested documents everything.
        self.take(length + {0x02: 0, 0x05: 1, 0x03: -4, 0x04: -4}[kind])

    def _value(self, kind: int) -> Any:
        match kind:
            case 0x01:
                return struct.unpack("<d", self.take(8))[0]
            case 0x02:
                length = struct.unpack("<i", self.take(4))[0]
                return str(self.take(length)[:-1], "utf-8")
            case 0x03:
                return self.document()
            case 0x04:
                return list(self.document().values())
            case 0x05:
                length = struct.unpack("<i", self.take(4))[0]
                subtype = self.take(1)[0]
                content = bytes(self.take(length))
                return UUID(bytes_le=content) if subtype == 4 else content
            case 0x07:
                return bytes(self.take(12)).hex()
            case 0x08:
                return self.take(1)[0] != 0
            case 0x09:
                milliseconds = struct.unpack("<q", self.take(8))[0]
                if milliseconds >= _LATEST_MS:
                    return _LATEST
                return _EPOCH + timedelta(milliseconds=milliseconds)
            case 0x10:
                return struct.unpack("<i", self.take(4))[0]
            case 0x12:
                return struct.unpack("<q", self.take(8))[0]
            case 0x13:
                low, middle, high, flags = struct.unpack("<4I", self.take(16))
                digits = high << 64 | middle << 32 | low
                return Decimal(f"{'-' if flags >> 31 else ''}{digits}E-{flags >> 16 & 0xFF}")
            case 0x0A | 0x7F | 0xFF:
                return None
        raise ValueError("unknown type")


# Double, ObjectId, Boolean, DateTime, Null, Int32, Int64, Decimal, MaxValue and MinValue.
_SIZES = {
    0x01: 8, 0x07: 12, 0x08: 1, 0x09: 8, 0x0A: 0, 0x10: 4, 0x12: 8, 0x13: 16, 0x7F: 0, 0xFF: 0,
}  # fmt: skip
_MALFORMED = (ValueError, IndexError, KeyError, OverflowError, struct.error)


def _confirmed_pages(log: memoryview) -> dict[int, memoryview]:
    """The newest pages of finished transactions. Whatever was never confirmed does not count."""
    newest: dict[int, memoryview] = {}
    waiting: dict[int, dict[int, memoryview]] = {}
    for start in range(0, len(log) - PAGE + 1, PAGE):
        page = log[start : start + PAGE]
        if not any(page[:16]):  # Space that was reserved but not written.
            continue
        transaction = _u32(page, 14)
        waiting.setdefault(transaction, {})[_u32(page, 0)] = page
        if page[18]:
            newest |= waiting.pop(transaction)
    return newest


def _u32(buffer: memoryview, at: int) -> int:
    value: int = struct.unpack_from("<I", buffer, at)[0]
    return value


def _address(buffer: memoryview, at: int) -> Address:
    number, slot = struct.unpack_from("<IB", buffer, at)
    return number, slot


def _state(path: Path) -> tuple[int, int, int] | None:
    try:
        found = path.stat()
    except FileNotFoundError:
        return None
    return found.st_ino, found.st_size, found.st_mtime_ns


def _damaged() -> LiteDbError:
    return LiteDbError(
        "The LiteDB file is damaged or incomplete. Open and close it once with the legacy "
        "application, then use a new copy."
    )
