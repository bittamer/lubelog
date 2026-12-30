"""Copies of backups at an S3-compatible destination: making them through trouble, and recovering
an installation from nothing else."""

import logging
import shutil
import traceback
from collections.abc import Iterator
from datetime import timedelta
from pathlib import Path
from typing import Any

import pytest
from django.core.management import CommandError
from django.db import connection
from django.utils import timezone

from apps.accounts.models import User
from apps.operations import backups, jobs, media, remote, replication, schedule, worker
from apps.operations.models import BackgroundJob, BackupCopy, BackupSchedule, CopyState

from .conftest import Browser
from .fake_s3 import FOLDER, FakeS3, HangUp, Stored
from .test_archives import (
    INVOICE,
    ISOLATED,
    Household,
    choose,
    contents,
    names,
    opened,
    restore,
    run,
    sql,
    turn,
    unpack,
)

pytestmark = pytest.mark.django_db(transaction=True)
OLD = [f"odometrix-scheduled-2020010{day}T000000Z.tar.gz" for day in range(1, 4)]


@pytest.fixture
def home(owner: User, sari: User) -> Household:
    return Household(sari)


@pytest.fixture
def folder(settings: Any) -> Path:
    path = Path(settings.BACKUP_ROOT)
    path.mkdir()
    return path


@pytest.fixture
def s3(settings: Any, monkeypatch: pytest.MonkeyPatch) -> Iterator[FakeS3]:
    """A deployment with a destination. Small parts make many of a small archive."""
    monkeypatch.setattr(replication, "_PART", 4000)
    monkeypatch.setattr("time.sleep", lambda _: None)
    settings.REPLICATE_BACKUPS = True
    with FakeS3() as fake:
        for name, value in fake.environ.items():
            monkeypatch.setenv(name, value)
        yield fake


@pytest.fixture
def archive(home: Household, folder: Path) -> Path:
    run("backup_installation", f"--output={folder / OLD[0]}")
    return folder / OLD[0]


def again() -> None:
    """Let the worker's next attempt come."""
    for job in BackgroundJob.objects.filter(name="replicate").exclude(finished_at=None):
        assert job.finished_at
        job.finished_at -= timedelta(hours=2)
        job.save()
    turn()


def attempts() -> list[str]:
    done = BackgroundJob.objects.filter(name="replicate").exclude(finished_at=None)
    return list(done.order_by("id").values_list("status", flat=True))


def state(archive: Path) -> str:
    return BackupCopy.objects.get(name=archive.name).state


def reported() -> tuple[str, int, bool]:
    found = replication.status()
    return str(found["status"]), found["waiting"], found["last_copied_at"] is not None


# Copying


def test_the_worker_copies_each_scheduled_backup_once(
    home: Household, folder: Path, s3: FakeS3
) -> None:
    turn()
    assert reported() == ("waiting", 0, False)  # Nothing to copy yet is not a success.
    choose(BackupSchedule.DAILY)
    turn()
    assert replication.every() == replication.CONTINUE  # A new backup does not wait for long.
    again()
    (made,) = names(folder)
    assert s3.archives == {made: (folder / made).read_bytes()}
    assert s3.uploads == {}
    assert reported() == ("ok", 0, True)
    asked = len(s3.asked)
    again()
    assert len(s3.asked) == asked
    assert set(attempts()) == {"succeeded"}

    operator = Browser()
    operator.login("owner")
    shown = operator.get("operations/config/").json()["backup"]
    assert shown["replicated"] is True
    assert (shown["replication"]["status"], shown["replication"]["waiting"]) == ("ok", 0)
    assert "Last copy" in operator.http.get("/admin/").content.decode()


def test_nothing_leaves_without_a_destination(archive: Path, s3: FakeS3, settings: Any) -> None:
    settings.REPLICATE_BACKUPS = False
    turn()
    assert s3.asked == []
    assert attempts() == []
    assert reported() == ("off", 0, False)


def test_the_newest_backup_goes_first_and_older_ones_follow(archive: Path, s3: FakeS3) -> None:
    for name in OLD[1:]:
        shutil.copy(archive, archive.with_name(name))
    shutil.copy(archive, archive.with_name("by-hand.tar.gz"))  # Nobody asked for this one.
    turn()
    assert list(s3.archives) == OLD[::-1]  # In the order they arrived.


def test_an_outage_disturbs_nobody_and_ends_by_itself(
    home: Household, folder: Path, s3: FakeS3
) -> None:
    s3.close()
    choose(BackupSchedule.DAILY)
    turn()
    (made,) = names(folder)
    assert "The archive is intact" in run("verify_backup", f"--input={folder / made}")
    assert BackgroundJob.objects.get(name="back_up", status="succeeded")
    assert attempts() == ["failed"]
    assert reported() == ("failing", 1, False)
    # Records and files are saved and opened as always, and the installation counts as ready.
    added = home.attach(INVOICE + b"during the outage")
    content = home.browser.get(f"{home.attachment(added)}content/")
    assert opened(content) == INVOICE + b"during the outage"
    assert home.browser.get("ready/").status_code == 200
    operator = Browser()
    operator.login("owner")
    assert "Failing" in operator.http.get("/admin/").content.decode()

    again()
    assert attempts() == ["failed", "failed"]
    s3.open()
    again()
    assert attempts() == ["failed", "failed", "succeeded"]
    assert s3.archives == {made: (folder / made).read_bytes()}
    assert reported() == ("ok", 0, True)


def test_attempts_grow_rarer_but_never_stop(archive: Path, s3: FakeS3) -> None:
    s3.close()
    waits = []
    for _ in range(9):
        again()
        waits.append(replication.every())
    assert waits[:3] == [timedelta(minutes=1), timedelta(minutes=2), timedelta(minutes=4)]
    assert waits[-1] == timedelta(hours=1)
    turn()  # Plans the next one, and it is not due yet.
    assert len(attempts()) == 9
    planned = BackgroundJob.objects.get(name="replicate", status="pending")
    assert planned.scheduled_for > timezone.now() + timedelta(minutes=50)


def test_an_interrupted_upload_goes_on_where_it_stopped(archive: Path, s3: FakeS3) -> None:
    def cut(operation: str) -> None:
        if operation == "send" and s3.count("send") > 3:
            raise HangUp

    s3.before = cut
    turn()
    assert (attempts(), state(archive)) == (["failed"], CopyState.SENDING)
    ((_, upload),) = s3.uploads.items()
    assert sorted(upload.parts) == [1, 2, 3]
    assert s3.archives == {}  # Nothing unfinished looks like a backup.

    s3.before = lambda _: None
    s3.asked.clear()
    again()
    assert s3.archives == {archive.name: archive.read_bytes()}
    assert s3.count("begin") == 0
    assert s3.count("send") == -(-archive.stat().st_size // 4000) - 3
    assert state(archive) == CopyState.COPIED


def test_a_killed_worker_loses_no_part(archive: Path, s3: FakeS3) -> None:
    class Killed(BaseException):
        pass

    original = remote.Destination.send
    sent: list[int] = []

    def send(self: Any, name: str, upload: str, number: int, content: bytes) -> str:
        if len(sent) == 2:
            raise Killed
        sent.append(number)
        return original(self, name, upload, number, content)

    with pytest.MonkeyPatch.context() as patch:
        patch.setattr(remote.Destination, "send", send)
        with pytest.raises(Killed):
            turn()
    assert BackgroundJob.objects.get(name="replicate").status == "running"
    s3.asked.clear()
    turn()  # Finds the abandoned run.
    again()
    assert state(archive) == CopyState.COPIED
    assert s3.count("send") == -(-archive.stat().st_size // 4000) - 2


def test_a_lost_answer_does_not_send_it_twice(archive: Path, s3: FakeS3) -> None:
    def lose(operation: str) -> None:
        if operation == "finish":
            raise HangUp

    s3.after = lose
    turn()
    assert state(archive) != CopyState.COPIED
    s3.after = lambda _: None
    s3.asked.clear()
    again()
    again()
    assert state(archive) == CopyState.COPIED
    assert s3.count("send") == s3.count("begin") == 0


def test_a_long_copy_leaves_room_for_other_jobs(
    archive: Path, s3: FakeS3, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(replication, "BUDGET_SECONDS", 0)
    turn()
    assert (s3.count("send"), state(archive)) == (1, CopyState.SENDING)
    assert attempts() == ["succeeded"]
    assert replication.every() == replication.CONTINUE
    assert reported() == ("waiting", 1, False)
    jobs.enqueue("clear_sessions")
    again()
    assert not BackgroundJob.objects.filter(
        name="clear_sessions", status="pending", recurring=False
    )
    parts = -(-archive.stat().st_size // 4000)
    for _ in range(2 * parts + 2):
        again()
    assert state(archive) == CopyState.COPIED
    assert (s3.count("send"), s3.count("read")) == (parts, parts)


def test_a_copy_that_differs_is_noticed_and_replaced(archive: Path, s3: FakeS3) -> None:
    def spoil(operation: str) -> None:
        if operation == "finish":
            (stored,) = s3.objects.values()
            stored.content = stored.content[:-1] + bytes([stored.content[-1] ^ 0xFF])

    s3.after = spoil
    turn()
    assert (attempts(), state(archive)) == (["failed"], CopyState.DAMAGED)
    assert reported() == ("failing", 1, False)
    s3.after = lambda _: None
    again()
    assert s3.archives == {archive.name: archive.read_bytes()}
    assert state(archive) == CopyState.COPIED


def test_a_damaged_archive_is_not_sent_and_holds_up_no_other(archive: Path, s3: FakeS3) -> None:
    bad = archive.with_name(OLD[2])
    bad.write_bytes(archive.read_bytes()[:-9])
    turn()
    assert list(s3.archives) == [archive.name]
    assert attempts() == ["failed"]
    assert reported() == ("failing", 1, True)
    assert names(archive.parent) == [archive.name, bad.name]  # Neither deleted nor littered.


@pytest.mark.parametrize("before", [CopyState.WAITING, CopyState.DAMAGED])
def test_another_archive_of_the_same_name_is_never_replaced(
    archive: Path, s3: FakeS3, before: CopyState
) -> None:
    """Two installations share a prefix by mistake."""
    BackupCopy.objects.create(name=archive.name, state=before, **media.fingerprint(archive))
    s3.objects[f"{FOLDER}/{archive.name}"] = Stored(b"somebody else's", "0" * 64)
    turn()
    assert attempts() == ["failed"]
    assert s3.archives == {archive.name: b"somebody else's"}
    assert s3.count("begin") == 0


def test_an_upload_the_destination_gave_up_starts_again(
    archive: Path, s3: FakeS3, monkeypatch: pytest.MonkeyPatch
) -> None:
    with monkeypatch.context() as patch:
        patch.setattr(replication, "BUDGET_SECONDS", 0)
        turn()
    s3.uploads.clear()
    again()
    again()
    assert s3.archives == {archive.name: archive.read_bytes()}


def test_a_restored_database_finds_the_copies_that_exist(archive: Path, s3: FakeS3) -> None:
    turn()
    BackupCopy.objects.all().delete()
    s3.asked.clear()
    again()
    assert state(archive) == CopyState.COPIED
    assert s3.count("send") == 0
    assert s3.count("read") > 0  # Checked once more, because nobody remembers.


def test_a_backup_deleted_before_its_copy_is_forgotten(
    archive: Path, s3: FakeS3, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(replication, "BUDGET_SECONDS", 0)
    turn()
    assert len(s3.uploads) == 1
    archive.unlink()
    again()
    assert (s3.uploads, s3.archives) == ({}, {})
    assert not BackupCopy.objects.exists()


def test_retention_here_deletes_nothing_there(archive: Path, s3: FakeS3) -> None:
    turn()
    choose(BackupSchedule.DAILY, keep=1)
    schedule.run()
    again()
    assert len(names(archive.parent)) == 1
    assert len(s3.archives) == 2


def test_only_one_process_sends(archive: Path, s3: FakeS3) -> None:
    other = connection.copy()
    try:
        with other.cursor() as cursor:
            cursor.execute("SELECT pg_advisory_lock(%s)", [replication._LOCK])
        turn()
        assert (s3.asked, attempts()) == ([], ["succeeded"])
    finally:
        other.close()
    again()
    assert state(archive) == CopyState.COPIED


# What must stay private


@pytest.mark.parametrize(
    "trouble", ["outage", "denied", "no bucket", "bad address", "bad bucket", "no credentials"]
)
def test_no_problem_names_the_destination(
    archive: Path, s3: FakeS3, monkeypatch: pytest.MonkeyPatch, caplog: Any, trouble: str
) -> None:
    private = [*s3.environ.values(), "127.0.0.1:"]
    match trouble:
        case "outage":
            s3.close()
        case "denied":
            s3.refuse["begin"] = (403, "AccessDenied")
        case "no bucket":
            monkeypatch.setenv("ODOMETRIX_BACKUP_BUCKET", "synthetic-other-dunlin")
            private.append("dunlin")
        case "bad address":
            monkeypatch.setenv("AWS_ENDPOINT_URL_S3", "http://synthetic-wigeon.example")
            private.append("wigeon")
        case "bad bucket":
            monkeypatch.setenv("ODOMETRIX_BACKUP_BUCKET", "synthetic/../smew")
            private.append("smew")
        case "no credentials":
            monkeypatch.delenv("AWS_SECRET_ACCESS_KEY")
    with caplog.at_level(logging.INFO):
        turn()
    assert attempts() == ["failed"]
    with pytest.raises(CommandError) as raised:
        run("replicate_backup", f"--input={archive}")
    said = [caplog.text, str(raised.value), "".join(traceback.format_exception(raised.value))]
    said += [job.error for job in BackgroundJob.objects.all()]
    said += [str(vars(copy)) for copy in BackupCopy.objects.all()]
    operator = Browser()
    operator.login("owner")
    said += [operator.get("operations/config/").content.decode()]
    said += [operator.http.get("/admin/").content.decode()]
    assert "job.error" in caplog.text
    assert not [word for word in private if any(word in text for text in said)]
    if trouble == "no credentials":
        assert "Not set: AWS_SECRET_ACCESS_KEY" in caplog.text
    if trouble == "denied":
        assert "AccessDenied (HTTP 403)" in caplog.text


def test_archives_do_not_say_where_copies_go(archive: Path, s3: FakeS3) -> None:
    turn()
    path = archive.with_name("later.tar.gz")
    run("backup_installation", f"--output={path}")
    files = unpack(path)
    dump, script = path.with_name("dump"), path.with_name("script.sql")
    dump.write_bytes(files["database.dump"])
    with script.open("w") as stream:
        backups._run("pg_restore", "--file=-", str(dump), to=stream)
    everything = b"\n".join([*files.values(), script.read_bytes()])
    assert archive.name.encode() in everything
    assert not [v for v in s3.environ.values() if v.encode() in everything]


# By hand


def test_an_operator_copies_one_backup(archive: Path, s3: FakeS3, settings: Any) -> None:
    settings.REPLICATE_BACKUPS = False  # The worker leaves it alone, and the command still works.
    by_hand = archive.rename(archive.with_name("before-upgrade.tar.gz"))
    assert "and read it back" in run("replicate_backup", f"--input={by_hand}")
    assert s3.archives == {by_hand.name: by_hand.read_bytes()}
    s3.asked.clear()
    assert "and read it back" in run("replicate_backup", f"--input={by_hand}")
    assert s3.asked
    s3.objects.clear()
    run("replicate_backup", f"--input={by_hand}")
    assert s3.archives == {by_hand.name: by_hand.read_bytes()}


def test_reusing_a_copied_name_cannot_report_a_false_success(archive: Path, s3: FakeS3) -> None:
    original = archive.read_bytes()
    run("replicate_backup", f"--input={archive}")
    archive.write_bytes(original[::-1])
    with pytest.raises(CommandError, match="Use a new name"):
        run("replicate_backup", f"--input={archive}")
    assert s3.archives == {archive.name: original}


def test_the_worker_finishes_what_an_operator_began(archive: Path, s3: FakeS3) -> None:
    by_hand = archive.rename(archive.with_name("before-upgrade.tar.gz"))
    s3.close()
    with pytest.raises(CommandError, match="not copied yet: EndpointConnectionError"):
        run("replicate_backup", f"--input={by_hand}")
    s3.open()
    turn()
    assert list(s3.archives) == [by_hand.name]


def test_what_cannot_be_restored_is_not_copied(archive: Path, s3: FakeS3, tmp_path: Path) -> None:
    alone = archive.with_name("database.tar.gz")
    run("backup_database", f"--output={alone}")
    cut = archive.with_name("cut.tar.gz")
    cut.write_bytes(archive.read_bytes()[:3000])
    outside = shutil.copy(archive, tmp_path / "outside.tar.gz")
    odd = shutil.copy(archive, archive.with_name("odd name.tar.gz"))
    for path, message in (
        (alone, "Only complete backups"),
        (cut, "damaged or incomplete"),
        (outside, "Put the archive into"),
        (odd, "Give the archive a name"),
        (archive.with_name("nothing.tar.gz"), "does not exist"),
    ):
        with pytest.raises(CommandError, match=message):
            run("replicate_backup", f"--input={path}")
    assert s3.asked == []
    assert not BackupCopy.objects.exists()


# Coming back from the destination alone


def test_an_isolated_installation_comes_back_without_the_local_archive(
    home: Household, archive: Path, s3: FakeS3, settings: Any, tmp_path: Path
) -> None:
    turn()
    files = Path(settings.MEDIA_ROOT)
    originals = contents(files)
    assert len(originals) == 3
    # The first server is gone: its archive, its files and its database.
    shutil.rmtree(archive.parent)
    files.rename(tmp_path / "lost")
    settings.MEDIA_ROOT = tmp_path / "elsewhere"
    settings.REPLICATE_BACKUPS = False
    fetched = tmp_path / "fetched.tar.gz"
    original = connection.settings_dict["NAME"]

    def use(name: str) -> None:
        connection.close()
        connection.settings_dict["NAME"] = name

    sql(f"DROP DATABASE IF EXISTS {ISOLATED}")
    use("a_database_that_does_not_exist")  # Fetching needs none.
    try:
        out = run("fetch_backup", "--latest", f"--output={fetched}")
    finally:
        use(original)
    assert f"Fetched {OLD[0]}" in out and "Scope: complete" in out
    sql(f"CREATE DATABASE {ISOLATED}")
    use(ISOLATED)
    try:
        assert "Private files in place: 3." in restore(fetched)
        assert sql("SELECT current_database()") == ISOLATED
        assert contents(tmp_path / "elsewhere") == originals
        mine = Browser()
        assert mine.login("sari").status_code == 200
        records = mine.get(f"garages/{home.garage.pk}/records/").json()["records"]
        assert [record["client_id"] for record in records] == [str(home.record.client_id)]
        for client_id in (home.receipt, home.manual):
            assert opened(mine.get(f"{home.attachment(client_id)}content/")) == INVOICE
        assert mine.get(home.photo).status_code == 200
    finally:
        use(original)
        sql(f"DROP DATABASE {ISOLATED} WITH (FORCE)")


def test_a_download_survives_broken_connections(archive: Path, s3: FakeS3, tmp_path: Path) -> None:
    turn()

    def cut(operation: str) -> None:
        if operation == "read" and s3.count("read") % 3:
            raise HangUp

    s3.before = cut
    output = tmp_path / "fetched.tar.gz"
    run("fetch_backup", f"--name={archive.name}", f"--output={output}")
    assert output.read_bytes() == archive.read_bytes()
    assert output.stat().st_mode & 0o777 == 0o600


@pytest.mark.parametrize("noted", [True, False])
def test_a_damaged_download_never_appears(
    archive: Path, s3: FakeS3, tmp_path: Path, noted: bool
) -> None:
    turn()
    (stored,) = s3.objects.values()
    middle = len(stored.content) // 2
    stored.content = stored.content[:middle] + b"\0" * 50 + stored.content[middle + 50 :]
    if not noted:  # Some tools lose it when they move an archive. The manifest still tells.
        stored.sha256 = ""
    out = tmp_path / "out"
    out.mkdir()
    with pytest.raises(CommandError, match=r"does not (match|hold)|damaged"):
        run("fetch_backup", "--latest", f"--output={out / 'fetched.tar.gz'}")
    assert list(out.iterdir()) == []


def test_fetching_lists_chooses_and_replaces_nothing(
    archive: Path, s3: FakeS3, tmp_path: Path
) -> None:
    output = tmp_path / "fetched.tar.gz"
    with pytest.raises(CommandError, match="no scheduled backup"):
        run("fetch_backup", "--latest", f"--output={output}")
    shutil.copy(archive, archive.with_name(OLD[1]))
    turn()
    run("replicate_backup", f"--input={shutil.copy(archive, archive.with_name('zz.tar.gz'))}")
    listed = run("fetch_backup", "--list")
    assert [line.split()[0] for line in listed.splitlines()[:-1]] == [*OLD[:2], "zz.tar.gz"]
    assert f"Fetched {OLD[1]}" in run("fetch_backup", "--latest", f"--output={output}")
    with pytest.raises(CommandError, match="already exists"):
        run("fetch_backup", "--latest", f"--output={output}")
    with pytest.raises(CommandError, match="no backup of that name"):
        run("fetch_backup", "--name=other.tar.gz", f"--output={tmp_path / 'other.tar.gz'}")
    with pytest.raises(CommandError, match="--output"):
        run("fetch_backup", "--latest")


def test_the_worker_stays_healthy_while_the_destination_is_silent(
    archive: Path, s3: FakeS3
) -> None:
    s3.close()
    turn()
    assert worker.status_at(worker.last_seen()) is worker.WorkerStatus.OK
