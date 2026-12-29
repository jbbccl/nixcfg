import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory


def run(home, *args, fail=False, select=None):
    result = subprocess.run(
        [sys.executable, Path(__file__).with_name("syncctl.py"), home / "config.json", *args],
        env={**os.environ, "HOME": str(home), "FZF_DEFAULT_OPTS": f"--filter={select}"},
        input="y\n" if select else "", capture_output=True, text=True,
    )
    assert (result.returncode != 0) == fail, (home.name, args, result.stdout, result.stderr)
    assert "Traceback" not in result.stderr, result.stderr
    return result.stdout


def send(src, dst):
    store = ".local/share/syncctl"
    shutil.copytree(src / store, dst / store, dirs_exist_ok=True)


def versions(home):
    return {line.split()[0] for line in run(home, "history", "world").splitlines() if line}


def homes(tmp):
    lap, pc = Path(tmp) / "lap", Path(tmp) / "pc"
    for home in (lap, pc):
        (home / "Games").mkdir(parents=True)
        (home / ".codex/sessions").mkdir(parents=True)
        (home / "config.json").write_text(json.dumps({
            "host": home.name,
            "resources": {
                "world": {"type": "snapshot", "path": "Games/world"},
                "codex": {"type": "collection", "path": ".codex/sessions"},
            },
        }))
    return lap, pc


def test_legacy_undo():
    with TemporaryDirectory() as tmp:
        lap, pc = homes(tmp)
        store = lap / ".local/share/syncctl/world"
        store.mkdir(parents=True)
        state = lap / ".local/state/syncctl/world.head"
        state.parent.mkdir(parents=True)
        record = dict(host="lap", time="2026-12-29", parents=[], files={"folder": None})
        for initial in (True, False):
            data = json.dumps(record).encode()
            key = hashlib.sha256(data).hexdigest()
            (store / (key + ".json")).write_bytes(data)
            state.write_text(key)
            run(lap, "undo", "world", fail=not initial)
            record["parents"] = [key]
        send(lap, pc)
        assert "undone" in run(pc, "history", "world")


def test_undo():
    with TemporaryDirectory() as tmp:
        lap, pc = homes(tmp)
        save, remote = lap / "Games/world/save", pc / "Games/world/save"
        save.parent.mkdir()
        save.write_text("first")
        run(lap, "push", "world")
        first, = versions(lap)
        send(lap, pc)
        run(lap, "undo", "", fail=True)
        run(lap, "undo", "world")
        run(lap, "undo", "world", fail=True)
        assert save.read_text() == "first" and "modified" in run(lap, "status", "world")
        send(lap, pc)
        run(pc, "pull", "world", fail=True)
        assert not remote.exists()
        assert "undone" in run(pc, "history", "world")
        run(pc, "export", "world", first, pc / "copy")
        assert (pc / "copy/save").read_text() == "first"

        run(lap, "push", "world")
        send(lap, pc)
        run(pc, "pull", "world")
        run(pc, "undo", "world", fail=True)
        save.write_text("second")
        run(lap, "push", "world")
        send(lap, pc)
        run(pc, "pull", "world")
        save.write_text("unsaved")
        run(lap, "undo", "world")
        assert save.read_text() == "unsaved"
        send(lap, pc)
        run(pc, "pull", "world", fail=True)
        assert remote.read_text() == "second"
        assert "modified" in run(pc, "status", "world")

        save.write_text("third")
        run(lap, "push", "world")
        send(lap, pc)
        remote.write_text("first")
        run(pc, "pull", "world")
        remote.write_text("fourth")
        run(pc, "push", "world")
        send(pc, lap)
        run(lap, "undo", "world", fail=True)
        run(lap, "pull", "world")
        assert save.read_text() == "fourth"

        save.write_text("fifth")
        run(lap, "push", "world")
        send(lap, pc)
        run(pc, "pull", "world")
        run(lap, "undo", "world")
        remote.write_text("offline")
        run(pc, "push", "world")
        send(pc, lap)
        save.write_text("fourth")
        run(lap, "pull", "world")
        assert save.read_text() == "offline"

        log = Path(".codex/sessions/2026/12/29/rollout-test.jsonl")
        (lap / log).parent.mkdir(parents=True)
        (lap / log).write_text("{}")
        run(lap, "push", "codex")
        run(lap, "undo", "codex")
        send(lap, pc)
        run(pc, "pull", "codex")
        assert not (pc / log).exists() and (lap / log).exists()


def test_sync():
    with TemporaryDirectory() as tmp:
        lap, pc = homes(tmp)

        save = Path("Games/world/level.dat")
        (lap / save).parent.mkdir()
        (lap / save).write_text("base")
        run(lap, "push", "world")
        base = versions(lap)
        send(lap, pc)
        blob = pc / ".local/share/syncctl/world" / hashlib.sha256(b"base").hexdigest()
        blob.write_bytes(b"truncated")
        run(pc, "pull", "world", fail=True)
        assert not (pc / save).parent.exists()
        send(lap, pc)
        run(pc, "pull", "world")
        assert (pc / save).read_text() == "base"

        (lap / save).write_text("lap")
        run(lap, "push", "world")
        old, = versions(lap) - base
        (pc / save).write_text("pc")
        send(lap, pc)
        run(pc, "pull", "world", fail=True)
        assert (pc / save).read_text() == "pc"
        run(pc, "push", "world")
        chosen, = versions(pc) - versions(lap)
        send(pc, lap)
        assert "conflict" in run(lap, "status")
        run(lap, "pull", "world", fail=True)
        assert (lap / save).read_text() == "lap"
        run(lap, "resolve", "world", select=chosen)
        run(lap, "undo", "world", fail=True)
        send(lap, pc)
        run(pc, "pull", "world")
        assert "conflict" not in run(pc, "status")
        assert (lap / save).read_text() == (pc / save).read_text() == "pc"

        export = pc / "export"
        run(pc, "export", "world", old, export)
        run(pc, "export", "world", chosen, export, fail=True)
        assert (export / "level.dat").read_text() == "lap"
        assert (pc / save).read_text() == "pc"
        run(pc, "restore", "world", old)
        run(pc, "undo", "world", fail=True)
        send(pc, lap)
        backup = lap / ".local/share/syncctl/world" / hashlib.sha256(b"pc").hexdigest()
        backup.unlink()
        run(lap, "pull", "world", fail=True)
        assert (lap / save).read_text() == "pc"
        send(pc, lap)
        run(lap, "pull", "world")
        assert (lap / save).read_text() == (pc / save).read_text() == "lap"

        session = Path(".codex/sessions/2026/12/29/rollout-example.jsonl")
        (lap / session).parent.mkdir(parents=True)
        (lap / session).write_text("{}\n")
        (lap / session).with_name("auth.json").write_text("private")
        run(lap, "push", "codex")
        send(lap, pc)
        run(pc, "pull", "codex")
        assert (pc / session).read_text() == "{}\n"
        assert not (pc / session).with_name("auth.json").exists()
        (pc / session).write_text("local")
        another = session.with_name("rollout-second.jsonl")
        (lap / another).write_text("second")
        run(lap, "push", "codex")
        send(lap, pc)
        run(pc, "pull", "codex", fail=True)
        assert (pc / session).read_text() == "local"
        assert (pc / another).read_text() == "second"

        (lap / save).with_name("link").symlink_to(lap / "config.json")
        run(lap, "push", "world", fail=True)

        payload = json.dumps({"host": "pc", "time": "2026-12-29", "parents": [],
                              "files": {"../escape": blob.name}}).encode()
        (blob.parent / (hashlib.sha256(payload).hexdigest() + ".json")).write_bytes(payload)
        run(pc, "pull", "world", fail=True)
        assert not (pc / "Games/escape").exists()

        cfg = pc / "config.json"
        config = json.loads(cfg.read_text())
        config["resources"]["world"]["path"] = ".local/state"
        cfg.write_text(json.dumps(config))
        run(pc, "push", "world", fail=True)


if __name__ == "__main__":
    test_legacy_undo()
    test_undo()
    test_sync()
