import gzip
import io
import json
import stat
import tarfile
from collections.abc import Callable, Iterator
from datetime import datetime
from pathlib import Path
from typing import Any

import pytest
from django.conf import settings
from django.core.management import CommandError, call_command
from django.db import connection
from django.utils import timezone

from apps.accounts.models import User
from apps.operations import backups, worker
from apps.operations.models import BackgroundJob, JobStatus, WorkerHeartbeat

from .conftest import PASSWORD, Browser

pytestmark = pytest.mark.django_db(transaction=True)
ISOLATED = "restore_target"


def sql(statement: str) -> Any:
    with connection.cursor() as cursor:
        cursor.execute(statement)
        return cursor.fetchone()[0] if cursor.description else None


def run(command: str, *args: str) -> str:
    out = io.StringIO()
    call_command(command, *args, stdout=out)
    return out.getvalue()


def restore(archive: Path, *args: str) -> str:
    return run("restore_database", f"--input={archive}", *args)


@pytest.fixture
def archive(tmp_path: Path, owner: User, sari: User) -> Path:
    path = tmp_path / "backup.tar.gz"
    out = run("backup_database", f"--output={path}")
    assert "database-only" in out
    assert "Media files" in out
    return path


@pytest.fixture
def isolated(transactional_db: None) -> Iterator[None]:
    """Point Django at another, empty database for the rest of the test."""
    original = connection.settings_dict["NAME"]

    def use(name: str) -> None:
        connection.close()
        connection.settings_dict["NAME"] = name

    sql(f"DROP DATABASE IF EXISTS {ISOLATED}")
    sql(f"CREATE DATABASE {ISOLATED}")
    use(ISOLATED)
    yield
    use(original)
    sql(f"DROP DATABASE {ISOLATED} WITH (FORCE)")


def unpack(archive: Path) -> dict[str, bytes]:
    with tarfile.open(archive) as tar:
        return {m.name: tar.extractfile(m).read() for m in tar}  # type: ignore[union-attr]


def pack(path: Path, files: dict[str, bytes]) -> Path:
    with tarfile.open(path, "w:gz") as tar:
        for name, content in files.items():
            member = tarfile.TarInfo(name)
            member.size = len(content)
            tar.addfile(member, io.BytesIO(content))
    return path


def test_the_manifest_describes_a_database_only_backup(archive: Path) -> None:
    files = unpack(archive)
    assert set(files) == {"manifest.json", "database.dump"}
    manifest = json.loads(files["manifest.json"])
    assert manifest["scope"] == "database-only"
    assert manifest["not_included"] == ["media files", "deployment secrets"]
    assert manifest["app_version"] == settings.VERSION
    assert manifest["postgresql_version"].startswith("17.")
    assert manifest["migrations"]["operations"] == "0002_installation_settings"
    assert manifest["rows"]["accounts_user"] == 2
    assert manifest["dump"]["bytes"] == len(files["database.dump"])
    assert datetime.fromisoformat(manifest["created_at"]).tzinfo
    assert stat.S_IMODE(archive.stat().st_mode) == 0o600
    assert [p.name for p in archive.parent.iterdir()] == ["backup.tar.gz"]


def test_the_archive_holds_no_deployment_secrets(archive: Path, tmp_path: Path) -> None:
    files = unpack(archive)
    dump = tmp_path / "dump"
    dump.write_bytes(files["database.dump"])
    script = tmp_path / "script.sql"
    with script.open("w") as stream:
        backups._run("pg_restore", "--file=-", str(dump), to=stream)
    contents = files["manifest.json"] + files["database.dump"] + script.read_bytes()
    assert b"accounts_user" in contents
    password = connection.settings_dict["PASSWORD"]
    for secret in (settings.SECRET_KEY, settings.NTFY_TOKEN, password):
        assert secret
        assert secret.encode() not in contents


def test_an_existing_file_is_never_replaced(archive: Path) -> None:
    before = archive.read_bytes()
    with pytest.raises(CommandError, match="already exists"):
        run("backup_database", f"--output={archive}")
    assert archive.read_bytes() == before


def test_an_interrupted_backup_leaves_nothing_behind(
    tmp_path: Path, owner: User, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setitem(connection.settings_dict, "PORT", "1")
    with pytest.raises(CommandError, match="pg_dump failed"):
        run("backup_database", f"--output={tmp_path / 'backup.tar.gz'}")
    assert list(tmp_path.iterdir()) == []


def test_an_administrator_signs_in_to_an_isolated_restore(
    archive: Path, isolated: None, browser: Browser
) -> None:
    assert backups.target_is_empty()
    out = restore(archive)  # An empty database needs no confirmation.
    assert "Restored database “restore_target”" in out
    assert sql("SELECT current_database()") == ISOLATED
    user = browser.login("owner").json()["user"]
    assert user["is_administrator"] is True
    assert browser.get("me/").status_code == 200
    call_command("migrate", check_unapplied=True, stdout=io.StringIO())
    # Sequences continue after the restored rows.
    BackgroundJob.objects.create(name="sample", scheduled_for=timezone.now())


def test_a_restore_replaces_a_damaged_database(archive: Path, browser: Browser) -> None:
    User.objects.all().delete()
    User.objects.create_user("stranger", PASSWORD)
    sql("CREATE TABLE left_over (id int)")
    with pytest.raises(CommandError, match="Pass --yes"):
        restore(archive)
    assert User.objects.get().username == "stranger"

    restore(archive, "--yes")
    assert set(User.objects.values_list("username", flat=True)) == {"owner", "sari"}
    assert sql("SELECT to_regclass('public.left_over')") is None
    assert browser.login("owner").status_code == 200


def test_a_wiped_schema_comes_back(archive: Path, browser: Browser) -> None:
    sql("DROP SCHEMA public CASCADE")
    sql("CREATE SCHEMA public")
    restore(archive)
    assert browser.login("owner").status_code == 200


def test_restored_workers_and_jobs_do_not_look_alive(tmp_path: Path, owner: User) -> None:
    worker.beat()
    BackgroundJob.objects.create(
        name="clear_sessions",
        recurring=True,
        status=JobStatus.RUNNING,
        attempts=1,
        scheduled_for=timezone.now(),
    )
    path = tmp_path / "backup.tar.gz"
    run("backup_database", f"--output={path}")
    restore(path, "--yes")
    assert not WorkerHeartbeat.objects.exists()
    call_command("run_worker", "--once")
    restored = BackgroundJob.objects.get(name="clear_sessions")
    assert restored.status == JobStatus.PENDING


def flip_a_byte(files: dict[str, bytes]) -> None:
    dump = bytearray(files["database.dump"])
    dump[len(dump) // 2] ^= 0xFF
    files["database.dump"] = bytes(dump)


def edit(change: Callable[[dict[str, Any]], object]) -> Callable[[dict[str, bytes]], None]:
    def apply(files: dict[str, bytes]) -> None:
        manifest = json.loads(files["manifest.json"])
        change(manifest)
        files["manifest.json"] = json.dumps(manifest).encode()

    return apply


@pytest.mark.parametrize(
    ("tamper", "message"),
    [
        (flip_a_byte, "does not match the checksum"),
        (lambda files: files.pop("database.dump"), "exactly a manifest and a dump"),
        (lambda files: files.pop("manifest.json"), "exactly a manifest and a dump"),
        (lambda files: files.update({"../escape": b""}), "exactly a manifest and a dump"),
        (lambda files: files.update({"manifest.json": b"{"}), "unreadable or incomplete"),
        (edit(lambda m: m.pop("rows")), "unreadable or incomplete"),
        (edit(lambda m: m["rows"].update({"x; DROP TABLE y": 1})), "unreadable or incomplete"),
        (edit(lambda m: m.update(scope="complete")), "cannot restore that kind"),
        (edit(lambda m: m["migrations"].update(accounts="9999_later")), "accounts.9999_later"),
        # Every check so far passes, so this one stops inside the restoring transaction.
        (edit(lambda m: m["rows"].update(accounts_user=3)), "Unexpected number of rows"),
    ],
)
def test_a_tampered_archive_changes_nothing(
    archive: Path, browser: Browser, tamper: Callable[[dict[str, bytes]], object], message: str
) -> None:
    files = unpack(archive)
    tamper(files)
    bad = pack(archive.with_name("bad.tar.gz"), files)
    User.objects.create_user("after-the-backup", PASSWORD)
    with pytest.raises(CommandError, match=message):
        restore(bad, "--yes")
    assert User.objects.count() == 3
    assert browser.login("after-the-backup").status_code == 200
    assert {p.name for p in archive.parent.iterdir()} == {"backup.tar.gz", "bad.tar.gz"}


@pytest.mark.parametrize("keep", [0, 100, 0.5, 0.99])
def test_a_cut_off_archive_changes_nothing(archive: Path, keep: float) -> None:
    whole = archive.read_bytes()
    size = int(len(whole) * keep) if keep < 1 else int(keep)
    bad = archive.with_name("bad.tar.gz")
    bad.write_bytes(whole[:size])
    with pytest.raises(CommandError, match="damaged or incomplete"):
        restore(bad, "--yes")
    assert User.objects.count() == 2


@pytest.mark.parametrize("position", [0.01, 0.3, 0.6, 0.999])
def test_a_damaged_archive_changes_nothing(archive: Path, position: float) -> None:
    content = bytearray(archive.read_bytes())
    content[int(len(content) * position)] ^= 0xFF
    bad = archive.with_name("bad.tar.gz")
    bad.write_bytes(content)
    with pytest.raises(CommandError):
        restore(bad, "--yes")
    assert User.objects.count() == 2


def test_a_file_that_is_not_an_archive_is_refused(tmp_path: Path) -> None:
    text = tmp_path / "notes.txt"
    text.write_text("not a backup")
    with pytest.raises(CommandError, match="damaged or incomplete"):
        restore(text, "--yes")
    zipped = tmp_path / "notes.gz"
    zipped.write_bytes(gzip.compress(b"not a backup"))
    with pytest.raises(CommandError, match="damaged or incomplete"):
        restore(zipped, "--yes")
    with pytest.raises(CommandError, match="does not exist"):
        restore(tmp_path / "missing.tar.gz", "--yes")
