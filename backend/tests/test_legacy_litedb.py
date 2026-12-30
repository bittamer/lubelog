"""The LiteDB reader gives back what the legacy application stored, or refuses."""

import importlib.util
import json
import random
import struct
from datetime import datetime
from decimal import Decimal
from pathlib import Path
from typing import Any

import pytest

from apps.legacy import litedb
from apps.legacy.litedb import PAGE, LiteDb, LiteDbError

LEGACY = Path(__file__).resolve().parents[2] / "fixtures" / "legacy"
SOURCES = ("primary", "sparse")
UNCONFIRMED = 99  # A transaction that never finished.


def stored(source: str) -> Any:
    """The records the LiteDB file was built from. test_legacy_fixtures.py checks that it was."""
    spec = importlib.util.spec_from_file_location("legacy_generate", LEGACY / "generate.py")
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    text = module.documents(getattr(module, source)())
    return json.loads(text, parse_float=Decimal)


def raw(source: str = "primary") -> bytes:
    return (LEGACY / source / "data" / "cartracker.db").read_bytes()


def alike(found: Any, expected: Any) -> bool:
    """Equal, apart from how LiteDB writes empty text, moments and enums."""
    if isinstance(expected, dict):
        found = {"Id" if name == "_id" else name: value for name, value in found.items()}
        return found.keys() == expected.keys() and all(
            alike(found[name], value) for name, value in expected.items()
        )
    if isinstance(expected, list):
        return len(found) == len(expected) and all(map(alike, found, expected))
    if isinstance(found, datetime):
        return bool(found.strftime("%Y-%m-%dT%H:%M:%S") == expected)
    if expected == "":
        return found is None
    if isinstance(found, str) and isinstance(expected, int):
        return found.isidentifier()  # The name of an enum's member.
    return bool(found == expected)


@pytest.mark.parametrize("source", SOURCES)
def test_every_document_comes_back_as_it_was_stored(source: str) -> None:
    database = LiteDb(raw(source))
    expected = stored(source)
    assert set(database.collections) == {table for table, rows in expected.items() if rows}
    for table, rows in expected.items():
        assert database.count(table) == len(rows)
        assert alike(database.documents(table), rows), table


def test_only_the_named_fields_are_read() -> None:
    assert LiteDb(raw()).documents("userrecords", ("_id", "UserName")) == [
        {"_id": 1, "UserName": "sari"},
        {"_id": 2, "UserName": "budi"},
    ]


def test_an_unknown_collection_is_empty() -> None:
    assert LiteDb(raw()).documents("nothing") == []
    assert LiteDb(raw()).count("nothing") == 0


def logged(page: bytes, transaction: int, *, confirmed: bool) -> bytes:
    changed = bytearray(page)
    struct.pack_into("<I?", changed, 14, transaction, confirmed)
    return bytes(changed)


def test_changes_that_still_wait_in_the_log_count(tmp_path: Path) -> None:
    """The legacy application merges its log only now and then, or when it stops."""
    whole = raw()
    pages = [whole[start : start + PAGE] for start in range(0, len(whole), PAGE)]
    kept = len(pages) // 2
    log = b"".join(
        [
            # An abandoned transaction would empty the database.
            logged(raw("sparse")[:PAGE], UNCONFIRMED, confirmed=False),
            bytes(PAGE),
            *(logged(page, 1, confirmed=False) for page in pages[kept:]),
            logged(pages[0], 1, confirmed=True),
        ]
    )
    # The old header is from before the collections existed.
    old = bytearray(pages[0])
    old[192:PAGE] = struct.pack("<ix", 5).ljust(PAGE - 192, b"\0")
    path = tmp_path / "cartracker.db"
    path.write_bytes(bytes(old) + b"".join(pages[1:kept]))
    assert not LiteDb.open(path).collections

    (tmp_path / "cartracker-log.db").write_bytes(log)
    merged, expected = LiteDb.open(path), LiteDb(whole)
    assert set(merged.collections) == set(expected.collections)
    for table in expected.collections:
        assert merged.documents(table) == expected.documents(table)


def test_it_refuses_a_file_that_changes_meanwhile(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    path = tmp_path / "cartracker.db"
    path.write_bytes(raw())
    read = Path.read_bytes

    def slowly(self: Path) -> bytes:
        content = read(self)
        with self.open("ab") as stream:  # The legacy application saves something.
            stream.write(bytes(PAGE))
        return content

    monkeypatch.setattr(Path, "read_bytes", slowly)
    with pytest.raises(LiteDbError, match="changed while it was read"):
        LiteDb.open(path)


@pytest.mark.parametrize(
    ("content", "reason"),
    [
        (b"", "not a LiteDB 5 file"),
        (b"SQLite format 3\0" * 1024, "not a LiteDB 5 file"),
        (b"\x01" + bytes(PAGE * 2 - 1), "encrypted"),
    ],
)
def test_it_refuses_other_files(content: bytes, reason: str) -> None:
    with pytest.raises(LiteDbError, match=reason):
        LiteDb(content)


def test_it_refuses_a_truncated_file() -> None:
    with pytest.raises(LiteDbError, match="damaged"):
        LiteDb(raw()[: PAGE * 20]).documents("gasrecords")


def test_it_refuses_records_that_the_index_lost() -> None:
    """Fewer records than the file holds must never look like a complete preview."""
    content = bytearray(raw("sparse"))
    # Point the first index node of the services past the second one.
    database = LiteDb(bytes(content))
    nodes = [
        (start, slot)
        for start in range(0, len(content), PAGE)
        if content[start + 4] == litedb._INDEX
        and struct.unpack_from("<I", content, start + 19)[0]
        == database._collections["servicerecords"]
        for slot in range(content[start + 30] + 1)
    ]

    def at(node: tuple[int, int]) -> int:
        start, slot = node
        return start + int(struct.unpack_from("<H", content, start + PAGE - (slot + 1) * 4 + 2)[0])

    first, second = at(nodes[2]), at(nodes[3])  # The first two nodes are the ends of the list.
    content[first + 17 : first + 22] = content[second + 17 : second + 22]
    with pytest.raises(LiteDbError, match="damaged"):
        LiteDb(bytes(content)).count("servicerecords")


def test_damage_never_ends_in_anything_but_a_refusal() -> None:
    chance = random.Random(41)
    whole = raw("sparse")
    refused = 0
    for _ in range(300):
        content = bytearray(whole)
        for _ in range(8):
            content[chance.randrange(PAGE, len(content))] = chance.randrange(256)
        try:
            database = LiteDb(bytes(content))
            for table in database.collections:
                database.documents(table)
        except LiteDbError:
            refused += 1
    assert refused
