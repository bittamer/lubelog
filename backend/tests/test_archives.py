"""Complete backups: the database together with every private file, and restoring them elsewhere."""

import hashlib
import io
import json
import re
import shutil
import stat
import tarfile
from collections.abc import Callable, Iterator
from datetime import timedelta
from pathlib import Path
from typing import Any
from uuid import uuid4

import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from django.core.management import CommandError, call_command
from django.db import connection
from django.db.migrations.recorder import MigrationRecorder
from django.utils import timezone
from PIL import Image

from apps.accounts.models import User
from apps.attachments.models import Attachment
from apps.garages.models import Garage
from apps.garages.services import ensure_personal_garage
from apps.operations import backups, configuration, media, schedule
from apps.operations.models import (
    BackgroundJob,
    BackupSchedule,
    InstallationSettings,
    JobStatus,
)
from apps.records.models import Record
from apps.vehicles.models import Vehicle

from .conftest import PASSWORD, Browser

pytestmark = pytest.mark.django_db(transaction=True)

ROOT = Path(__file__).resolve().parents[2]
ISOLATED = "archive_target"
INVOICE = b"%PDF-1.7\n% synthetic invoice \xe2\xe3\xcf\xd3\n%%EOF\n"
Files = dict[str, bytes]


def sql(statement: str) -> Any:
    with connection.cursor() as cursor:
        cursor.execute(statement)
        return cursor.fetchone()[0] if cursor.description else None


def run(command: str, *args: str) -> str:
    out = io.StringIO()
    call_command(command, *args, stdout=out, stderr=out)
    return out.getvalue()


def restore(archive: Path, *args: str) -> str:
    return run("restore_installation", f"--input={archive}", *args)


def contents(root: Path) -> Files:
    return {p.relative_to(root).as_posix(): p.read_bytes() for p in root.rglob("*") if p.is_file()}


def unpack(archive: Path) -> Files:
    with tarfile.open(archive) as tar:
        return {m.name: tar.extractfile(m).read() for m in tar}  # type: ignore[union-attr]


def pack(path: Path, files: Files, *more: tarfile.TarInfo) -> Path:
    with tarfile.open(path, "w:gz") as tar:
        for name, content in files.items():
            member = tarfile.TarInfo(name)
            member.size = len(content)
            tar.addfile(member, io.BytesIO(content))
        for member in more:
            tar.addfile(member, io.BytesIO(b"\0" * member.size))
    return path


def opened(response: Any) -> bytes:
    assert response.status_code == 200
    return b"".join(response.streaming_content)


def picture() -> SimpleUploadedFile:
    out = io.BytesIO()
    Image.new("RGB", (64, 40), "orange").save(out, "JPEG")
    return SimpleUploadedFile("photo.jpg", out.getvalue())


class Household:
    """An owner with a photographed vehicle, a record and its receipt, and a second document."""

    def __init__(self, owner: User) -> None:
        self.browser = Browser()
        assert self.browser.login(owner.username).status_code == 200
        self.garage: Garage = ensure_personal_garage(owner)
        self.vehicle = Vehicle.objects.create(
            garage=self.garage, name="XSR 155", vehicle_class="motorcycle", powertrain="combustion"
        )
        self.record = Record.objects.create(
            garage=self.garage,
            vehicle=self.vehicle,
            record_type="reading",
            occurred_at=timezone.now(),
            author=owner,
            client_id=uuid4(),
        )
        self.photo = f"garages/{self.garage.pk}/vehicles/{self.vehicle.pk}/photo/"
        assert self.browser.upload(self.photo, photo=picture()).status_code == 200
        self.receipt = self.attach(record_id=str(self.record.client_id))
        self.manual = self.attach()

    def attach(self, content: bytes = INVOICE, **more: str) -> str:
        client_id = str(uuid4())
        response = self.browser.upload(
            self.attachment(client_id),
            file=SimpleUploadedFile("invoice.pdf", content),
            vehicle_id=str(self.vehicle.pk),
            **more,
        )
        assert response.status_code == 200, response.content
        return client_id

    def attachment(self, client_id: str) -> str:
        return f"garages/{self.garage.pk}/attachments/{client_id}/"


@pytest.fixture
def home(owner: User, sari: User) -> Household:
    return Household(sari)


@pytest.fixture
def archive(tmp_path: Path, home: Household) -> Path:
    folder = tmp_path / "archives"
    folder.mkdir()
    out = run("backup_installation", f"--output={folder / 'complete.tar.gz'}")
    assert "read it back" in out
    assert "complete, with 3 private files" in out
    return folder / "complete.tar.gz"


@pytest.fixture
def isolated(
    transactional_db: None, tmp_path: Path, settings: Any, archive: Path
) -> Iterator[Path]:
    """Another, empty database and media directory. The first ones stay to compare with."""
    original = connection.settings_dict["NAME"]

    def use(name: str) -> None:
        connection.close()
        connection.settings_dict["NAME"] = name

    sql(f"DROP DATABASE IF EXISTS {ISOLATED}")
    sql(f"CREATE DATABASE {ISOLATED}")
    use(ISOLATED)
    settings.MEDIA_ROOT = tmp_path / "elsewhere"
    yield tmp_path / "elsewhere"
    use(original)
    sql(f"DROP DATABASE {ISOLATED} WITH (FORCE)")


# What an archive holds


def test_the_manifest_describes_everything(archive: Path, media: Path) -> None:
    files = unpack(archive)
    manifest = json.loads(files.pop("manifest.json"))
    dump = files.pop("database.dump")
    assert files == {f"media/{name}": content for name, content in contents(media).items()}
    assert (manifest["format"], manifest["scope"]) == (2, "complete")
    assert manifest["not_included"] == ["deployment secrets"]
    assert manifest["dump"]["sha256"] == hashlib.sha256(dump).hexdigest()
    assert manifest["rows"]["attachments_attachment"] == 2
    assert set(manifest["migrations"]) >= {"accounts", "records", "operations"}
    assert manifest["postgresql_version"].startswith("17.")
    listed = manifest["media"]
    assert listed["missing"] == []
    assert listed["columns"] == ["attachments_attachment.file", "vehicles_vehicle.photo"]
    assert listed["files"] == {
        name: {"bytes": len(content), "sha256": hashlib.sha256(content).hexdigest()}
        for name, content in contents(media).items()
    }
    assert manifest["configuration"]["ODX_AUTH_MODE"] == "local"
    assert manifest["configuration"]["ODX_SESSION_IDLE_DAYS"] == "30"
    assert stat.S_IMODE(archive.stat().st_mode) == 0o600
    assert [p.name for p in archive.parent.iterdir()] == ["complete.tar.gz"]
    with tarfile.open(archive) as tar:
        assert {(m.uid, m.gid, m.uname, m.gname, m.mode) for m in tar} == {(0, 0, "", "", 0o600)}


def test_the_archive_holds_no_deployment_secrets(
    home: Household, tmp_path: Path, settings: Any, monkeypatch: pytest.MonkeyPatch
) -> None:
    # As in a deployment that uses everything, with the credentials of #48 beside it.
    settings.AUTH_MODE = "hybrid"
    settings.OIDC_ISSUER = "https://id.example.com"
    secrets = [str(read()) for read in configuration.SECRETS.values()]
    for name in ("AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY"):
        secrets.append(f"synthetic-{name}")
        monkeypatch.setenv(name, secrets[-1])
    path = tmp_path / "complete.tar.gz"
    run("backup_installation", f"--output={path}")
    files = unpack(path)
    dump, script = tmp_path / "dump", tmp_path / "script.sql"
    dump.write_bytes(files["database.dump"])
    with script.open("w") as stream:
        backups._run("pg_restore", "--file=-", str(dump), to=stream)
    everything = b"\n".join([*files.values(), script.read_bytes(), "\n".join(files).encode()])
    assert b"https://id.example.com" in everything
    assert b"accounts_user" in everything
    assert all(secrets)
    assert not [secret for secret in secrets if secret.encode() in everything]
    # Whoever restores learns which ones to bring.
    assert json.loads(files["manifest.json"])["secrets_to_supply"] == list(configuration.SECRETS)


def test_every_deployment_setting_is_either_public_or_secret() -> None:
    """A new setting must be sorted, or it would be missing from backups without a word."""
    assert not configuration.PUBLIC.keys() & configuration.SECRETS.keys()
    compose = (ROOT / "compose.yaml").read_text()
    given = set(re.findall(r"^    (ODX_\w+):", compose, re.MULTILINE))
    assert given - {"ODX_DB_HOST"} == configuration.PUBLIC.keys() | configuration.SECRETS.keys()


def test_a_file_without_a_row_is_left_out(home: Household, media: Path, tmp_path: Path) -> None:
    (media / "garages" / "stray.jpg").write_bytes(b"left by a crash")
    path = tmp_path / "complete.tar.gz"
    assert "with 3 private files" in run("backup_installation", f"--output={path}")


def test_a_lost_file_is_declared_and_the_rest_restores(
    home: Household, media: Path, tmp_path: Path
) -> None:
    name = Attachment.objects.get(client_id=home.manual).file.name
    (media / name).unlink()
    path = tmp_path / "complete.tar.gz"
    assert "lost before this backup: 1" in run("backup_installation", f"--output={path}")
    assert json.loads(unpack(path)["manifest.json"])["media"]["missing"] == [name]
    assert "lost before it was made: 1" in run("verify_backup", f"--input={path}")
    assert "lost before the backup was made: 1" in restore(path, "--yes")
    assert opened(home.browser.get(f"{home.attachment(home.receipt)}content/")) == INVOICE
    assert home.browser.get(f"{home.attachment(home.manual)}content/").status_code == 404


def test_an_absent_media_directory_is_not_taken_for_lost_files(
    home: Household, settings: Any, tmp_path: Path
) -> None:
    settings.MEDIA_ROOT = tmp_path / "not-mounted"
    with pytest.raises(CommandError, match="does not exist"):
        run("backup_installation", f"--output={tmp_path / 'complete.tar.gz'}")
    assert not (tmp_path / "complete.tar.gz").exists()


@pytest.mark.parametrize("moment", ["describe", "_pack"])
def test_a_file_removed_during_the_backup_starts_it_again(
    home: Household, tmp_path: Path, monkeypatch: pytest.MonkeyPatch, moment: str
) -> None:
    """The first snapshot still names the file. The archive must not."""
    owner: Any = media if moment == "describe" else backups
    original = getattr(owner, moment)
    calls: list[int] = []

    def slow(*args: Any) -> Any:
        calls.append(1)
        if len(calls) == 1:
            assert home.browser.delete(home.attachment(home.manual)).status_code == 204
        return original(*args)

    monkeypatch.setattr(owner, moment, slow)
    path = tmp_path / "complete.tar.gz"
    assert "with 2 private files" in run("backup_installation", f"--output={path}")
    assert len(calls) == 2
    manifest = json.loads(unpack(path)["manifest.json"])
    assert manifest["media"]["missing"] == []
    assert len(manifest["media"]["files"]) == 2


def test_changes_that_never_stop_end_the_backup(
    home: Household, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    def changed(*_: Any) -> None:
        raise media.Changed

    monkeypatch.setattr(media, "describe", changed)
    folder = tmp_path / "archives"
    folder.mkdir()
    with pytest.raises(CommandError, match="kept being removed"):
        run("backup_installation", f"--output={folder / 'complete.tar.gz'}")
    assert list(folder.iterdir()) == []


def test_work_during_the_backup_does_not_reach_it(
    home: Household, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    original = media.describe

    def slow(names: Any) -> Any:
        home.attach(INVOICE + b"later")
        return original(names)

    monkeypatch.setattr(media, "describe", slow)
    path = tmp_path / "complete.tar.gz"
    assert "with 3 private files" in run("backup_installation", f"--output={path}")
    assert Attachment.objects.count() == 3
    assert json.loads(unpack(path)["manifest.json"])["rows"]["attachments_attachment"] == 2


def test_an_archive_that_cannot_be_read_back_never_appears(
    home: Household, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    original = backups._pack

    def spoil(work: Path, manifest: dict[str, Any]) -> None:
        original(work, manifest)
        archive = work / "archive"
        content = bytearray(archive.read_bytes())
        content[len(content) // 2] ^= 0xFF
        archive.write_bytes(content)

    monkeypatch.setattr(backups, "_pack", spoil)
    folder = tmp_path / "archives"
    folder.mkdir()
    with pytest.raises(CommandError):
        run("backup_installation", f"--output={folder / 'complete.tar.gz'}")
    assert list(folder.iterdir()) == []


def test_a_full_disk_is_noticed_before_it_is_full(
    archive: Path, monkeypatch: pytest.MonkeyPatch, media: Path
) -> None:
    before = contents(media)
    usage = shutil.disk_usage(archive.parent)
    monkeypatch.setattr(shutil, "disk_usage", lambda _: usage._replace(free=100))
    with pytest.raises(CommandError, match="not enough space"):
        run("backup_installation", f"--output={archive.with_name('another.tar.gz')}")
    with pytest.raises(CommandError, match="not enough space"):
        restore(archive, "--yes")
    assert contents(media) == before
    assert [p.name for p in archive.parent.iterdir()] == ["complete.tar.gz"]


def test_a_database_of_another_version_is_not_backed_up(home: Household, tmp_path: Path) -> None:
    recorder = MigrationRecorder(connection)
    latest = max(name for app, name in recorder.applied_migrations() if app == "attachments")
    recorder.record_unapplied("attachments", latest)
    try:
        with pytest.raises(CommandError, match="older than Odometrix"):
            run("backup_installation", f"--output={tmp_path / 'complete.tar.gz'}")
    finally:  # No test resets this table.
        recorder.record_applied("attachments", latest)


# Restoring elsewhere


def test_a_whole_installation_comes_back_in_isolation(
    archive: Path, home: Household, media: Path, isolated: Path
) -> None:
    photo = contents(media)
    out = restore(archive)  # Nothing is there yet, so nothing has to be confirmed.
    assert "Restored database “archive_target”" in out
    assert "Private files in place: 3." in out
    assert "They stay" not in out
    assert sql("SELECT current_database()") == ISOLATED
    assert contents(isolated) == photo
    for entry in isolated.rglob("*"):
        assert stat.S_IMODE(entry.stat().st_mode) == (0o700 if entry.is_dir() else 0o600)

    # Every account signs in as before, and the administrator still is one.
    operator, mine = Browser(), Browser()
    assert operator.login("owner").json()["user"]["is_administrator"] is True
    assert mine.login("sari").json()["user"]["is_administrator"] is False
    records = mine.get(f"garages/{home.garage.pk}/records/").json()["records"]
    assert [record["client_id"] for record in records] == [str(home.record.client_id)]
    vehicles = mine.get(f"garages/{home.garage.pk}/vehicles/").json()["vehicles"]
    assert [vehicle["name"] for vehicle in vehicles] == ["XSR 155"]
    # The files open for their owner and for nobody else.
    for client_id in (home.receipt, home.manual):
        assert opened(mine.get(f"{home.attachment(client_id)}content/")) == INVOICE
        assert operator.get(f"{home.attachment(client_id)}content/").status_code == 404
    assert mine.get(home.photo).status_code == 200
    # Life goes on: the schema is current and new rows and files find their place.
    call_command("migrate", check_unapplied=True, stdout=io.StringIO())
    home.browser = mine
    added = home.attach(INVOICE + b"later")
    assert opened(mine.get(f"{home.attachment(added)}content/")) == INVOICE + b"later"
    assert len(contents(isolated)) == 4
    assert len(contents(media)) == 3  # The first installation noticed nothing.


def test_a_restore_reports_settings_that_differ(archive: Path, settings: Any) -> None:
    settings.PUBLIC_ORIGIN = "https://garage.example.com"
    out = restore(archive, "--yes")
    assert (
        'ODX_PUBLIC_ORIGIN is "https://garage.example.com" here and was "http://localhost:8080"'
        in out
    )
    assert "ODX_AUTH_MODE is" not in out


def test_existing_files_need_confirmation_and_newer_ones_stay(
    archive: Path, home: Household, isolated: Path
) -> None:
    isolated.mkdir()
    (isolated / "newer.pdf").write_bytes(b"the only copy")
    with pytest.raises(CommandError, match=r"already has files.*Pass --yes"):
        restore(archive)
    assert backups.target_is_empty()
    assert contents(isolated) == {"newer.pdf": b"the only copy"}
    assert "does not mention: 1. They stay." in restore(archive, "--yes")
    assert len(contents(isolated)) == 4


def test_a_restore_repairs_lost_and_damaged_files(
    archive: Path, home: Household, media: Path
) -> None:
    before = contents(media)
    lost, damaged, _ = sorted(before)
    (media / lost).unlink()
    (media / damaged).write_bytes(b"damaged")
    Record.objects.filter(pk=home.record.pk).update(record_type="note")
    with pytest.raises(CommandError, match="already has tables"):
        restore(archive)
    restore(archive, "--yes")
    assert contents(media) == before
    assert Record.objects.get(pk=home.record.pk).record_type == "reading"


def test_left_overs_of_a_killed_restore_disappear(archive: Path, media: Path) -> None:
    before = contents(media)
    (media / ".restore-killed").mkdir()
    (media / ".restore-killed" / "copy.jpg").write_bytes(b"private")
    restore(archive, "--yes")
    assert contents(media) == before


# Archives that must not be trusted


def edit(change: Callable[[dict[str, Any]], object]) -> Callable[[Files], None]:
    def apply(files: Files) -> None:
        manifest = json.loads(files["manifest.json"])
        change(manifest)
        files["manifest.json"] = json.dumps(manifest).encode()

    return apply


def some_file(files: Files) -> str:
    return min(name for name in files if name.startswith("media/"))


def flip_a_byte(files: Files) -> None:
    name = some_file(files)
    files[name] = files[name][:-1] + bytes([files[name][-1] ^ 0xFF])


def drop_completely(files: Files) -> None:
    """Consistent in itself, but the database still names the file."""
    name = some_file(files)
    del files[name]
    edit(lambda m: m["media"]["files"].pop(name.removeprefix("media/")))(files)


def rename(to: str) -> Callable[[Files], None]:
    def apply(files: Files) -> None:
        name = some_file(files)
        files[f"media/{to}"] = files.pop(name)

        def change(manifest: dict[str, Any]) -> None:
            listed = manifest["media"]["files"]
            listed[to] = listed.pop(name.removeprefix("media/"))

        edit(change)(files)

    return apply


def resize(files: Files) -> None:
    name = some_file(files).removeprefix("media/")
    edit(lambda m: m["media"]["files"][name].update(bytes=10**15))(files)


@pytest.mark.parametrize(
    ("tamper", "message"),
    [
        (flip_a_byte, "private file does not match the checksum"),
        (lambda files: files.pop(some_file(files)), "exactly a manifest"),
        (lambda files: files.pop("database.dump"), "exactly a manifest"),
        (lambda files: files.update({"media/extra.jpg": b"extra"}), "exactly a manifest"),
        (lambda files: files.update({"../escape": b""}), "exactly a manifest"),
        (rename("../../escape.jpg"), "unreadable or incomplete"),
        (rename("/tmp/escape.jpg"), "unreadable or incomplete"),
        (rename("garages/.restore-x/escape.jpg"), "unreadable or incomplete"),
        (rename("garages/escape.jpg\n"), "unreadable or incomplete"),
        (rename("garages/renamed.jpg"), "is not listed"),
        (resize, "not enough space"),
        (drop_completely, "is not listed"),
        (edit(lambda m: m.pop("media")), "unreadable or incomplete"),
        (edit(lambda m: m.pop("configuration")), "unreadable or incomplete"),
        (edit(lambda m: m["media"].update(columns=["x; DROP TABLE y"])), "unreadable"),
        (edit(lambda m: m.update(format=1)), "cannot restore that kind"),
        (edit(lambda m: m.update(format=3)), "cannot restore that kind"),
        (edit(lambda m: m.update(scope="database-only", format=1)), "unreadable or incomplete"),
        (edit(lambda m: m["migrations"].update(records="9999_later")), "records.9999_later"),
        # Every check so far passes, so this one stops inside the restoring transaction.
        (edit(lambda m: m["rows"].update(records_record=5)), "Unexpected number of rows"),
    ],
)
def test_a_tampered_archive_changes_neither_database_nor_files(
    archive: Path, home: Household, media: Path, tamper: Callable[[Files], object], message: str
) -> None:
    files = unpack(archive)
    tamper(files)
    bad = pack(archive.with_name("bad.tar.gz"), files)
    # Something to put back and something to repair, so that a late failure has to undo both.
    lost, damaged, _ = sorted(contents(media))
    (media / lost).unlink()
    (media / damaged).write_bytes(b"damaged")
    (media / lost).parent.rmdir() if not any((media / lost).parent.iterdir()) else None
    before, folders = contents(media), sorted(media.rglob("*"))
    User.objects.create_user("after-the-backup", PASSWORD)
    with pytest.raises(CommandError, match=message):
        restore(bad, "--yes")
    assert User.objects.count() == 3
    assert contents(media) == before
    assert sorted(media.rglob("*")) == folders
    assert {p.name for p in archive.parent.iterdir()} == {"complete.tar.gz", "bad.tar.gz"}
    assert not list(archive.parents[1].rglob("escape*"))


@pytest.mark.parametrize("kind", [tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.GNUTYPE_SPARSE])
def test_only_plain_files_are_unpacked(archive: Path, media: Path, kind: bytes) -> None:
    files = unpack(archive)
    name = some_file(files)
    member = tarfile.TarInfo(name)
    member.type, member.linkname = kind, "/etc/passwd"
    del files[name]
    bad = pack(archive.with_name("bad.tar.gz"), files, member)
    before = contents(media)
    with pytest.raises(CommandError, match="exactly a manifest"):
        restore(bad, "--yes")
    assert contents(media) == before


def test_a_file_listed_twice_is_refused(archive: Path) -> None:
    files = unpack(archive)
    twice = tarfile.TarInfo(some_file(files))
    bad = pack(archive.with_name("bad.tar.gz"), files, twice)
    with pytest.raises(CommandError, match="exactly a manifest"):
        run("verify_backup", f"--input={bad}")


@pytest.mark.parametrize("keep", [0, 0.2, 0.5, 0.9, 0.999])
def test_a_cut_off_archive_is_refused(archive: Path, media: Path, keep: float) -> None:
    whole = archive.read_bytes()
    bad = archive.with_name("bad.tar.gz")
    bad.write_bytes(whole[: int(len(whole) * keep)])
    before = contents(media)
    for command in ("verify_backup", "restore_installation"):
        with pytest.raises(CommandError, match="damaged or incomplete"):
            run(command, f"--input={bad}")
    assert contents(media) == before
    assert User.objects.count() == 2


def test_verifying_changes_nothing_and_shows_what_is_needed(archive: Path, media: Path) -> None:
    before = contents(media)
    out = run("verify_backup", f"--input={archive}")
    assert "The archive is intact." in out
    assert "Private files: 3," in out
    assert '  ODX_PUBLIC_ORIGIN="http://localhost:8080"' in out
    assert "Secrets it does not hold: ODX_SECRET_KEY, ODX_DB_PASSWORD" in out
    assert contents(media) == before
    assert [p.name for p in archive.parent.iterdir()] == ["complete.tar.gz"]


# Backups of the database alone


def test_an_earlier_backup_restores_with_either_command(
    home: Household, media: Path, tmp_path: Path
) -> None:
    path = tmp_path / "database.tar.gz"
    run("backup_database", f"--output={path}")
    before = contents(media)
    assert "not part of it" in run("verify_backup", f"--input={path}")
    for command in ("restore_database", "restore_installation"):
        User.objects.create_user("after-the-backup", PASSWORD)
        assert "Restored database" in run(command, f"--input={path}", "--yes")
        assert User.objects.count() == 2
        assert contents(media) == before


def test_restoring_only_the_database_of_a_complete_backup_is_refused(archive: Path) -> None:
    User.objects.create_user("after-the-backup", PASSWORD)
    with pytest.raises(CommandError, match="with restore_installation"):
        run("restore_database", f"--input={archive}", "--yes")
    assert User.objects.count() == 3


# On a schedule


def choose(when: BackupSchedule, keep: int = 7) -> None:
    InstallationSettings.objects.update_or_create(
        pk=1, defaults={"backup_schedule": when, "backup_keep": keep}
    )


def turn() -> None:
    call_command("run_worker", "--once")


def runs() -> list[tuple[str, int]]:
    jobs = BackgroundJob.objects.filter(name="back_up").order_by("id")
    return list(jobs.values_list("status", "attempts"))


def let_pass(time: timedelta) -> None:
    for job in BackgroundJob.objects.filter(name="back_up").exclude(finished_at=None):
        assert job.finished_at
        job.finished_at -= time
        job.save()


@pytest.fixture
def folder(settings: Any) -> Path:
    return Path(settings.BACKUP_ROOT)


def names(folder: Path) -> list[str]:
    return sorted(p.name for p in folder.iterdir())


def test_nothing_runs_until_an_administrator_chooses_a_schedule(
    home: Household, folder: Path
) -> None:
    turn()
    assert runs() == []
    assert not folder.exists()


def test_the_worker_backs_up_on_the_chosen_days(home: Household, folder: Path) -> None:
    choose(BackupSchedule.WEEKLY)
    turn()  # The first one at once, so that whoever turned it on sees that it works.
    turn()
    assert runs() == [("succeeded", 1), ("pending", 0)]
    (first,) = names(folder)
    assert re.fullmatch(r"odometrix-scheduled-\d{8}T\d{6}Z\.tar\.gz", first)
    assert "complete" in run("verify_backup", f"--input={folder / first}")

    # Two backups in one second would need the same name.
    first = (folder / first).rename(folder / "odometrix-scheduled-20200101T000000Z.tar.gz").name
    let_pass(timedelta(days=2))
    turn()
    assert names(folder) == [first]
    # A shorter interval also reaches the run that is planned already.
    choose(BackupSchedule.DAILY)
    turn()
    assert len(names(folder)) == 2

    let_pass(timedelta(days=2))
    choose(BackupSchedule.OFF)
    turn()
    assert runs() == [("succeeded", 1), ("succeeded", 1)]


def test_a_failed_backup_deletes_nothing_and_is_tried_again(
    home: Household, folder: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    folder.mkdir()
    old = folder / "odometrix-scheduled-20200101T000000Z.tar.gz"
    old.write_bytes(b"old")
    choose(BackupSchedule.WEEKLY, keep=1)
    with monkeypatch.context() as patch:
        patch.setitem(connection.settings_dict, "PASSWORD", "wrong-synthetic")
        patch.setattr(connection, "close", lambda: None)
        turn()
        assert runs() == [("pending", 1)]
        assert "wrong-synthetic" not in BackgroundJob.objects.get(name="back_up").error
        for _ in range(2):
            BackgroundJob.objects.filter(name="back_up").update(scheduled_for=timezone.now())
            turn()
    assert runs() == [("failed", 3)]
    assert names(folder) == [old.name]
    # Not a week later but the next day.
    let_pass(timedelta(days=1))
    turn()
    assert runs()[-1] == (JobStatus.SUCCEEDED, 1)
    assert len(names(folder)) == 1
    assert not old.exists()


def test_only_scheduled_backups_over_the_limit_are_deleted(home: Household, folder: Path) -> None:
    folder.mkdir()
    old = [f"odometrix-scheduled-2020010{day}T000000Z.tar.gz" for day in range(1, 5)]
    by_hand = ["2020-01-01.tar.gz", "odometrix-scheduled-20200101T000000Z.tar.gz.copy"]
    for name in (*old, *by_hand):
        (folder / name).write_bytes(b"synthetic")
    # What a worker that was killed left behind.
    (folder / ".scheduled-killed").mkdir()
    (folder / ".scheduled-killed" / "archive").write_bytes(b"private")
    (folder / ".backup-by-hand").mkdir()
    choose(BackupSchedule.DAILY, keep=3)
    turn()
    left = names(folder)
    assert len(left) == 6
    assert set(left) >= {old[2], old[3], *by_hand, ".backup-by-hand"}


def test_the_last_backup_without_a_gap_outlives_the_limit(
    home: Household, folder: Path, media: Path
) -> None:
    folder.mkdir()
    gapless = folder / "odometrix-scheduled-20200101T000000Z.tar.gz"
    run("backup_installation", f"--output={gapless}")
    shutil.copy(gapless, folder / "odometrix-scheduled-20190101T000000Z.tar.gz")
    name = Attachment.objects.get(client_id=home.manual).file.name
    lost = (media / name).read_bytes()
    (media / name).unlink()
    choose(BackupSchedule.DAILY, keep=1)
    for _ in range(2):
        schedule.run()
        assert len(names(folder)) == 2
        assert gapless.exists()
        newest = folder / names(folder)[-1]
        aside = newest.with_name("odometrix-scheduled-20210101T000000Z.tar.gz")
        newest.rename(aside)  # Two in one second would need the same name.
    # Once the file is back, the ordinary limit applies.
    (media / name).write_bytes(lost)
    schedule.run()
    assert len(names(folder)) == 1
    assert not gapless.exists()


def test_retention_checks_more_than_the_manifest(
    home: Household, folder: Path, media: Path
) -> None:
    folder.mkdir()
    good = folder / "odometrix-scheduled-20200101T000000Z.tar.gz"
    bad = folder / "odometrix-scheduled-20210101T000000Z.tar.gz"
    run("backup_installation", f"--output={good}")
    bad.write_bytes(good.read_bytes()[:-8])
    assert not backups.read_manifest(bad)["media"]["missing"]
    (media / Attachment.objects.get(client_id=home.manual).file.name).unlink()
    choose(BackupSchedule.DAILY, keep=1)
    schedule.run()
    assert good.exists()


def test_a_restore_preserves_displaced_originals(archive: Path, media: Path) -> None:
    aside = media / ".restore-killed" / ".aside-previous"
    aside.mkdir(parents=True)
    (aside / "0").write_bytes(b"original")
    with pytest.raises(CommandError, match="interrupted restore"):
        restore(archive, "--yes")
    assert (aside / "0").read_bytes() == b"original"


def test_a_link_cannot_redirect_backup_or_restore(
    archive: Path, media: Path, tmp_path: Path
) -> None:
    outside = tmp_path / "outside"
    (media / "garages").rename(outside)
    (media / "garages").symlink_to(outside, target_is_directory=True)
    before = contents(outside)
    with pytest.raises(CommandError, match="regular private file"):
        restore(archive, "--yes")
    with pytest.raises(CommandError, match="regular private file"):
        run("backup_installation", f"--output={tmp_path / 'other.tar.gz'}")
    assert contents(outside) == before
