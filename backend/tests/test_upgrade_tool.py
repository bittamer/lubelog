"""The host-side tool must not start writers against a database of uncertain version."""

import fcntl
import importlib.util
import os
import sys
from pathlib import Path
from types import ModuleType

import pytest


@pytest.fixture
def tool(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> ModuleType:
    script = Path(__file__).resolve().parents[2] / "tools" / "upgrade.py"
    spec = importlib.util.spec_from_file_location("upgrade", script)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    (tmp_path / ".env").write_text("ODX_IMAGE=odometrix:new\n")
    monkeypatch.setattr(module, "ROOT", tmp_path)
    monkeypatch.delenv("ODX_IMAGE", raising=False)
    monkeypatch.delenv("COMPOSE_ENV_FILES", raising=False)
    monkeypatch.setattr(module, "docker", lambda *a, **kw: pytest.fail("Unexpected Docker call"))
    return module


def test_a_concurrent_command_stops_before_docker(
    tool: ModuleType, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.chdir(tool.ROOT)
    monkeypatch.setattr(sys, "argv", ["upgrade.py", "run", "odometrix:next"])
    monkeypatch.setattr(tool.signal, "signal", lambda *args: None)
    directory = os.open(tool.ROOT, os.O_RDONLY)
    try:
        fcntl.flock(directory, fcntl.LOCK_EX)
        with pytest.raises(SystemExit, match="in progress"):
            tool.main()
    finally:
        os.close(directory)


def test_interrupted_restore_keeps_writers_stopped_and_can_retry(
    tool: ModuleType, monkeypatch: pytest.MonkeyPatch
) -> None:
    files = tool.Files()
    files.note(
        {
            "state": "done",
            "previous": {"image": "odometrix:old", "id": "old"},
            "backup": {"name": "prior.tar.gz", "sha256": "digest"},
        }
    )
    monkeypatch.setattr(tool, "image_id", lambda image: "old")
    monkeypatch.setattr(tool, "checksum", lambda *args: "digest")
    monkeypatch.setattr(tool, "compose", lambda *args: None)
    events = []
    monkeypatch.setattr(tool, "stop", lambda: events.append("stop"))
    monkeypatch.setattr(tool, "start", lambda: events.append(files.env.read_text().strip()))
    monkeypatch.setattr(tool, "verify", lambda identity: events.append(identity))
    monkeypatch.setattr(tool, "operate", lambda *args: None)

    def interrupt(image: str, command: str, *args: str) -> None:
        if command == "restore_installation":
            raise tool.Interrupted("SIGHUP")

    monkeypatch.setattr(tool, "manage", interrupt)
    with pytest.raises(tool.Interrupted):
        tool.recover(files, True)
    assert files.read()["state"] == "recovering"
    assert events == ["stop"]
    with pytest.raises(tool.Failed, match="Recovery did not finish"):
        tool.run(files, "odometrix:another", 1)
    monkeypatch.setattr(tool, "manage", lambda *args: None)
    tool.recover(files, True)
    assert files.read()["state"] == "recovered"
    assert events == ["stop", "stop", "ODX_IMAGE=odometrix:old", "old"]
