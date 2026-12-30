"""The portable legacy archive: everything a LubeLogger installation holds, except its secrets.

A ZIP file that opens without Odometrix. It has the documents of every table as JSON and every file
of images/ and documents/ as it was, with a manifest that lists and checksums all of it. An archive
gets its name only after it was read back and compared with the source. See
docs/adr/0050-reconcile-and-keep-a-legacy-archive.md.
"""

import hashlib
import json
import os
import re
import unicodedata
import zipfile
import zlib
from collections.abc import Iterator
from dataclasses import dataclass, field
from datetime import date, datetime, time
from decimal import Decimal
from pathlib import Path, PurePosixPath
from typing import IO, Any
from urllib.parse import urlsplit, urlunsplit

from django.conf import settings
from django.utils import timezone

from apps.operations.backups import PARTIAL, BackupError, new_archive, require_space

from .media import FOLDERS, FileState, Media
from .preview import Choices
from .records import files_of
from .sources import ENUMS, READ, Document, Source

KIND = "odometrix-legacy-archive"
FORMAT = 1
MANIFEST, README = "manifest.json", "README.txt"
RECORDS, FILES = "records/", "files/"

_CHUNK = 1024 * 1024
_MOST_JSON = 1024**3  # Of one table. It is read into memory.
_DATES = ("Date", "DateCreated", "DateModified")
_MIDNIGHT = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}.*")
# No table that is read has such a field. One from an unknown version should not bring it along.
_SECRET = re.compile(
    r"pass[\s_-]*(?:word|phrase)|secret|token|(?:api|private|access)[\s_-]*key|credential|e[\s_-]*mail",
    re.IGNORECASE,
)
_LITEDB = b"** This is a LiteDB file **"
_PRIVATE = {
    "cartracker.db",
    "cartracker-log.db",
    "userconfig.json",
    "serverconfig.json",
    ".env",
    ".s3_secrets",
}

ABOUT = """\
This is everything a LubeLogger installation held when somebody moved to Odometrix, except
passwords, tokens, API keys, email addresses, preferences and the grants of administrators and
households. It needs neither program.

records/    One file of JSON for each table, with every field. supplyrecords.json is the stock,
            equipmentrecords.json the equipment, inspectionrecords.json the inspections and
            extrafields.json how custom fields were defined, where an Id is an ImportMode.
files/      Every photo and document as it was uploaded. A record names its files by location, so
            /images/a.jpg is files/images/a.jpg here.
manifest.json
            What is here with its size and SHA-256, which file belongs to which record, the units
            and currency of the numbers, what the codes in the records mean, and what was left out.

It is private. It names people and holds receipts, notes and whatever else its owners wrote down.
Keep it with your backups.
"""


class ArchiveError(Exception):
    """An archive that cannot be written or trusted. The message is for the operator."""


@dataclass(frozen=True)
class Omission:
    """Something of the source that the archive does not hold."""

    code: str
    message: str
    table: str = ""
    records: tuple[int, ...] = ()
    location: str = ""
    # The operator has to accept it. The others are left out on purpose.
    lost: bool = False


@dataclass
class Contents:
    """What an archive should hold, or what one was found to hold."""

    manifest: dict[str, Any]
    records: dict[str, list[Document]]
    files: dict[str, Path] = field(default_factory=dict)  # Only of a source.
    omissions: list[Omission] = field(default_factory=list)  # Only of a source.


# From the source


def describe(source: Source, media: Media, choices: Choices) -> Contents:
    """What an archive of this source has to hold. Both databases give the same."""
    omissions: list[Omission] = []
    records = {
        table: [_portable(source, table, d, omissions) for d in source.documents.get(table, [])]
        for table in READ
    }
    found = Contents({}, records, omissions=_joined(omissions))
    attachments = list(_attachments(source, media, found))
    for path in media.present():
        _take(found, media, path.resolve())
    for location, reason in media.skipped():
        message = f"Something in the media directory that {reason}."
        found.omissions.append(Omission("file", message, location=location, lost=True))
    counts = source.counts
    for what, count in {
        "Passwords and email addresses": counts["userrecords"],
        "Tokens": counts["tokenrecords"],
        "API keys": counts["apikeyrecords"],
        "Administrator grants": sum(person.administrator for person in source.people),
        "Household grants": counts["userhouseholdrecords"],
        "Preferences": counts["userconfigrecords"],
    }.items():
        if count:
            found.omissions.append(Omission("secret", f"{what}: {count}"))
    for table in source.unknown:
        message = "An unknown table. It is not read, because it could hold secrets."
        found.omissions.append(Omission("unknown_table", message, table=table, lost=True))
    names = {person.id: person.username for person in source.people}
    found.manifest = {
        "kind": KIND,
        "format": FORMAT,
        "installation": choices.installation,
        # The source names none of these. They are what its operator said.
        "units": {
            "distance": choices.distance_unit,
            "fuel": choices.fuel_unit,
            "currency": choices.currency,
        },
        "people": [{"id": number, "username": name} for number, name in sorted(names.items())],
        "opened_by": {
            str(vehicle["Id"]): sorted(
                names.get(person, f"user {person}")
                for person, number in source.access
                if number == vehicle["Id"]
            )
            for vehicle in source.documents["vehicles"]
        },
        "attachments": attachments,
        "codes": ENUMS,
        "left_out": [
            {
                "code": omission.code,
                "message": omission.message,
                "table": omission.table or None,
                "records": list(omission.records),
                "location": omission.location or None,
            }
            for omission in found.omissions
        ],
    }
    return found


def _portable(
    source: Source, table: str, document: Document, omissions: list[Omission]
) -> Document:
    number = document["Id"]
    whole = dict(document)
    for name in _DATES:
        if moment := source.moments.get((table, number, name)):
            whole[name] = moment

    def plain(name: str, value: Any) -> Any:
        if isinstance(value, dict):
            kept = {}
            label = str(value.get("Name") or "")  # Of a custom field.
            for key, inner in value.items():
                secret = key if _SECRET.search(key) else ""
                if key.casefold() == "value" and _SECRET.search(label):
                    secret = label
                if secret:
                    message = f"What “{secret}” holds, because its name sounds like a secret."
                    omissions.append(Omission("secret_field", message, table, (number,)))
                else:
                    kept[str(key)] = plain(key, inner)
            return dict(sorted(kept.items()))  # The same order from either database.
        if isinstance(value, (list, tuple)):
            return [plain(name, item) for item in value]
        if name in ("Location", "ImageLocation", "MapLocation") and "://" in str(value or ""):
            address = _public_address(str(value))
            if address != value:
                message = (
                    "What follows the path of a web address, and any name and password in it. "
                    "They can open what it leads to."
                )
                omissions.append(Omission("web_address", message, table, (number,)))
            return address
        return _scalar(name, value)

    portable: Document = plain("", whole)
    return portable


def _scalar(name: str, value: Any) -> Any:
    if value is None or value == "":  # LiteDB cannot tell them apart.
        return None
    if isinstance(value, (bool, int)):
        return value
    if isinstance(value, float):
        value = Decimal(repr(value))
    if isinstance(value, Decimal):
        if not value.is_finite():
            return str(value)
        if value == value.to_integral_value():
            return int(value)
        # A number where that loses nothing, and text where a reader would round it.
        exact = Decimal(repr(float(value))) == value
        return float(value) if exact else f"{value.normalize():f}"
    if name in _DATES and isinstance(value, str) and _MIDNIGHT.fullmatch(value):
        try:
            value = datetime.fromisoformat(value).replace(tzinfo=None)
        except ValueError:
            return value
    if isinstance(value, datetime):
        if value.year == 1:  # What the legacy application stores when it has no date.
            return None
        day = value.time() == time.min
        return value.date().isoformat() if day else value.replace(tzinfo=None).isoformat()
    if isinstance(value, date):
        return value.isoformat()
    return value.hex() if isinstance(value, bytes) else str(value)


def _public_address(address: str) -> str:
    """Without a name, a password, a query and a fragment, which can all open what it leads to."""
    try:
        parts = urlsplit(address)
        return urlunsplit((parts.scheme, parts.netloc.rpartition("@")[2], parts.path, "", ""))
    except ValueError:
        return address.partition("://")[0] + "://"


def _joined(omissions: list[Omission]) -> list[Omission]:
    """One for each reason, with all of its records."""
    grouped: dict[tuple[str, str, str], list[int]] = {}
    for one in omissions:
        numbers = grouped.setdefault((one.code, one.message, one.table), [])
        numbers += [number for number in one.records if number not in numbers]
    return [Omission(c, m, t, tuple(numbers)) for (c, m, t), numbers in sorted(grouped.items())]


def _attachments(source: Source, media: Media, found: Contents) -> Iterator[dict[str, Any]]:
    """Which file belongs to which record, and what became of those that are not here."""
    for table in READ:
        for document in source.documents.get(table, []):
            named = [(file.name, file.location) for file in files_of(table, document)]
            if table == "vehicles":
                named += [
                    (title, document.get(name) or "")
                    for name, title in (("ImageLocation", "Photo"), ("MapLocation", "Map"))
                ]
            for name, location in named:
                if not location or location.startswith("/defaults/"):
                    continue
                state, path = media.state(location), None
                if state is FileState.LINK:
                    location = _public_address(location)
                elif state in _WITHOUT_FILE:
                    found.omissions.append(
                        Omission(
                            "file",
                            f"A file that {_WITHOUT_FILE[state]}.",
                            table,
                            (document["Id"],),
                            location,
                            lost=True,
                        )
                    )
                else:
                    ready = state is FileState.READY
                    path = _take(found, media, media.locate(location), anywhere=ready)
                yield {
                    "table": table,
                    "record": document["Id"],
                    "name": name or None,
                    "location": location,
                    "file": path,
                    "state": state.value,
                }


_WITHOUT_FILE = {
    FileState.MISSING: "is missing",
    FileState.UNREADABLE: "cannot be read",
    FileState.OUTSIDE: "is outside the media directory",
}


def _take(found: Contents, media: Media, path: Path, *, anywhere: bool = False) -> str | None:
    """Plan to archive a file, unless it is or could be a copy of the secrets."""
    inside = path.relative_to(media.root.resolve())
    name = FILES + inside.as_posix()
    if name in found.files:
        return name
    reason = _refusal(path, inside, name, anywhere=anywhere)
    if reason is None:
        found.files[name] = path
        return name
    omission = Omission("file", f"A file that {reason}.", location=f"/{inside}", lost=True)
    if omission not in found.omissions:
        found.omissions.append(omission)
    return None


def _refusal(path: Path, inside: Path, name: str, *, anywhere: bool) -> str | None:
    if not anywhere and inside.parts[0] not in FOLDERS:
        # Beside them lie the database, its settings and temporary copies of both.
        return "is in neither images/ nor documents/"
    if not _is_safe(name):
        return "has a name that no archive can hold"
    try:
        secrets = _holds_secrets(path)
    except OSError:
        return "cannot be read"
    return "is or holds a copy of the database or its settings, with secrets" if secrets else None


def _holds_secrets(path: Path) -> bool:
    if path.name.lower() in _PRIVATE:
        return True
    with path.open("rb") as stream:
        if stream.read(64)[32:59] == _LITEDB:
            return True
        if not zipfile.is_zipfile(stream):
            return False
        try:
            with zipfile.ZipFile(stream) as inner:
                return any(
                    PurePosixPath(n.replace("\\", "/")).name.lower() in _PRIVATE
                    for n in inner.namelist()
                )
        except (zipfile.BadZipFile, ValueError, NotImplementedError):
            return False  # Not one that LubeLogger made.


def _is_safe(name: str) -> bool:
    """Whether unpacking it can only ever write below the chosen directory."""
    try:
        name.encode()
    except UnicodeEncodeError:
        return False
    path = PurePosixPath(name)
    return (
        str(path) == name
        and not path.is_absolute()
        and ".." not in path.parts
        and len(path.parts) > 1
        and "\\" not in name  # Windows takes it for a slash.
        and not any(unicodedata.category(character) == "Cc" for character in name)
    )


# Writing


def write(output: Path, wanted: Contents) -> Contents:
    """Write an archive, read it back and compare it with the source before it gets its name."""
    try:
        with new_archive(output, ".legacy-") as work:
            require_space(work, sum(path.stat().st_size for path in wanted.files.values()))
            _pack(work / PARTIAL, wanted)
            written = read(work / PARTIAL)
            if differences := compare(written, wanted):
                raise ArchiveError(f"The archive does not match the source. {differences[0]}")
            return written
    except BackupError as error:
        raise ArchiveError(str(error)) from error


def _pack(partial: Path, wanted: Contents) -> None:
    now = timezone.now()
    entries: dict[str, dict[str, Any]] = {}
    handle = os.fdopen(os.open(partial, os.O_CREAT | os.O_RDWR | os.O_EXCL, 0o600), "w+b")
    with handle, zipfile.ZipFile(handle, "w") as archive:

        def add(name: str, content: bytes | IO[bytes]) -> dict[str, Any]:
            member = zipfile.ZipInfo(name, now.timetuple()[:6])
            member.compress_type = zipfile.ZIP_DEFLATED
            member.external_attr = 0o600 << 16
            digest, size = hashlib.sha256(), 0
            with archive.open(member, "w", force_zip64=not isinstance(content, bytes)) as target:
                for chunk in [content] if isinstance(content, bytes) else _chunks(content):
                    digest.update(chunk)
                    size += len(chunk)
                    target.write(chunk)
            return {"bytes": size, "sha256": digest.hexdigest()}

        add(README, ABOUT.encode())
        for table, documents in wanted.records.items():
            name = f"{RECORDS}{table}.json"
            entries[name] = {"documents": len(documents), **add(name, _json(documents))}
        for name, path in sorted(wanted.files.items()):
            with path.open("rb") as stream:
                entries[name] = add(name, stream)
        head = {"created_at": now.isoformat(timespec="seconds"), "app_version": settings.VERSION}
        add(MANIFEST, _json(wanted.manifest | head | {"contents": entries}))
    with partial.open("rb") as stream:
        os.fsync(stream.fileno())


def _json(value: Any) -> bytes:
    return (json.dumps(value, indent=1, ensure_ascii=False, allow_nan=False) + "\n").encode()


def _chunks(stream: IO[bytes]) -> Iterator[bytes]:
    while chunk := stream.read(_CHUNK):
        yield chunk


# Reading


def read(source: Path, unpack_to: Path | None = None) -> Contents:
    """Check every byte of an archive and return its records. Needs neither source nor database.

    With a directory, everything is also unpacked there. It has to be new or empty.
    """
    try:
        with zipfile.ZipFile(source) as archive:
            manifest = _manifest(archive)
            contents: dict[str, dict[str, Any]] = manifest["contents"]
            names = archive.namelist()
            if sorted(names) != sorted([README, MANIFEST, *contents]):
                raise ArchiveError("The archive does not hold exactly what its manifest lists.")
            if unpack_to is not None:
                _prepare(unpack_to, sum(entry["bytes"] for entry in contents.values()))
            records = {}
            for name, entry in contents.items():
                kept = _unpack(archive, name, entry, unpack_to)
                if name.startswith(RECORDS):
                    documents = json.loads(kept, parse_float=Decimal)
                    if not isinstance(documents, list) or len(documents) != entry["documents"]:
                        raise ArchiveError(f"{name} holds another number of records.")
                    records[name.removeprefix(RECORDS).removesuffix(".json")] = documents
            for name in (README, MANIFEST):
                content = archive.read(name)  # Compares its checksum as well.
                if unpack_to is not None:
                    _save(unpack_to / name, content)
    except FileNotFoundError as error:
        raise ArchiveError(f"{error.filename or source} does not exist.") from error
    except (zipfile.BadZipFile, zlib.error, EOFError, ValueError, NotImplementedError) as error:
        raise ArchiveError("The archive is damaged or incomplete.") from error
    except BackupError as error:
        raise ArchiveError(str(error)) from error
    except OSError as error:
        raise ArchiveError(f"Could not use {source}: {error.strerror or error}.") from error
    return Contents(manifest, records)


def _manifest(archive: zipfile.ZipFile) -> dict[str, Any]:
    unreadable = ArchiveError("This is not a legacy archive, or its manifest is incomplete.")
    if MANIFEST not in archive.namelist() or archive.getinfo(MANIFEST).file_size > _MOST_JSON:
        raise unreadable
    try:
        manifest = json.loads(archive.read(MANIFEST))
        if manifest["kind"] != KIND:
            raise unreadable
        if manifest["format"] != FORMAT:
            raise ArchiveError("Another version of Odometrix made this archive. Use that one.")
        tables = {f"{RECORDS}{table}.json" for table in READ}
        valid = (
            isinstance(manifest["created_at"], str)
            and isinstance(manifest["attachments"], list)
            and isinstance(manifest["left_out"], list)
            and tables <= manifest["contents"].keys()
            and all(
                _is_safe(name)
                and (name in tables or name.startswith(FILES))
                and type(entry["bytes"]) is int
                and re.fullmatch(r"[0-9a-f]{64}", entry["sha256"])
                and (name not in tables or type(entry["documents"]) is int)
                for name, entry in manifest["contents"].items()
            )
        )
    except (ValueError, KeyError, TypeError, AttributeError, RecursionError) as error:
        raise unreadable from error
    if not valid:
        raise unreadable
    return dict(manifest)


def _unpack(
    archive: zipfile.ZipFile, name: str, entry: dict[str, Any], unpack_to: Path | None
) -> bytes:
    """Read one member to its end. Returns the content of records, and nothing for a file."""
    digest, size, kept = hashlib.sha256(), 0, bytearray()
    is_json = name.startswith(RECORDS)
    wrong = ArchiveError(f"{name} does not match its checksum in the manifest.")
    if is_json and entry["bytes"] > _MOST_JSON:
        raise ArchiveError(f"{name} is too large to read.")
    target = None if unpack_to is None else unpack_to / name
    if target:
        target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with archive.open(name) as stream, (target or Path(os.devnull)).open("wb") as out:
        if target:
            os.fchmod(out.fileno(), 0o600)
        for chunk in _chunks(stream):
            size += len(chunk)
            if size > entry["bytes"]:
                raise wrong
            digest.update(chunk)
            out.write(chunk)
            if is_json:
                kept += chunk
    if (size, digest.hexdigest()) != (entry["bytes"], entry["sha256"]):
        raise wrong
    return bytes(kept)


def _prepare(directory: Path, size: int) -> None:
    if directory.exists() and (not directory.is_dir() or any(directory.iterdir())):
        raise ArchiveError(f"{directory} is not an empty directory. Nothing was unpacked.")
    directory.mkdir(mode=0o700, exist_ok=True)
    require_space(directory, size)


def _save(path: Path, content: bytes) -> None:
    path.write_bytes(content)
    path.chmod(0o600)


# Comparing


def compare(found: Contents, wanted: Contents) -> list[str]:
    """How an archive differs from its source, in words. Files are read again from the source."""
    differences = []
    for table in READ:
        # As they come back from JSON, where a decimal is a decimal again.
        expected = json.loads(_json(wanted.records[table]), parse_float=Decimal)
        before = {document["Id"]: document for document in expected}
        after = {document.get("Id"): document for document in found.records.get(table, [])}
        for what, numbers in (
            ("lacks", before.keys() - after.keys()),
            ("has too many", after.keys() - before.keys()),
            ("differs in", {n for n in before.keys() & after.keys() if before[n] != after[n]}),
        ):
            if numbers:
                listed = ", ".join(map(str, sorted(numbers, key=str)[:5]))
                differences.append(f"{table} {what} {len(numbers)} records: {listed}.")
        if len(found.records.get(table, [])) != len(expected) and before.keys() == after.keys():
            differences.append(f"{table} names a record twice.")
    contents = found.manifest["contents"]
    held = {name for name in contents if name.startswith(FILES)}
    for name in sorted(held ^ wanted.files.keys()):
        differences.append(f"{name} is only in the {'archive' if name in held else 'source'}.")
    for name in sorted(held & wanted.files.keys()):
        try:
            with wanted.files[name].open("rb") as stream:
                digest = hashlib.file_digest(stream, "sha256").hexdigest()
        except OSError:
            digest = ""
        if digest != contents[name]["sha256"]:
            differences.append(f"{name} is another file in the source.")
    says: dict[str, Any] = json.loads(_json(wanted.manifest))
    for name, value in says.items():
        if name != "codes" and found.manifest.get(name) != value:
            differences.append(f"The manifest says something else about {name}.")
    return differences
