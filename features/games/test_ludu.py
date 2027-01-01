import json
import os
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory


with TemporaryDirectory() as tmp:
    root = Path(tmp)
    local = root / "backups/lap"
    config = json.dumps({
        "hosts": ["lap", "pc", "third"],
        "manifest": {"enable": False},
        "backup": {"path": str(local), "format": {"chosen": "zip"}},
        "restore": {"path": str(local)},
    })

    def run(*args, fail=False, answer=""):
        result = subprocess.run(
            [sys.executable, Path(__file__).with_name("ludu.py"), "ludusavi", config, *args],
            env={**os.environ, "HOME": tmp}, capture_output=True, text=True, input=answer,
        )
        assert (result.returncode != 0) == fail, result
        return result.stdout + result.stderr

    world = root / "my saves/mc-test"
    world.mkdir(parents=True)
    (world / "level.dat").write_text("test")
    (world / "session.lock").touch()
    preview = run("push", world, "--preview")
    assert "/ludusavi/mc-test/level.dat" in preview and "session.lock" not in preview
    assert "移走旧存档" in run("pull", world, fail=True)

    def history(host, *versions, key="mc-test"):
        game = root / "backups" / host / key
        game.mkdir(parents=True)
        backups = []
        for day, version in enumerate(versions, 1):
            (game / version).touch()
            backups.append({
                "name": version, "when": f"2027-01-{day:02}T00:00:00Z",
                "files": {f"/ludusavi/{key}/{host}.dat": {"hash": "abc", "size": 4}},
                "registry": {"hash": None}, "children": [],
            })
        (game / "mapping.yaml").write_text(json.dumps({
            "name": game.name, "drives": {"drive-0": ""}, "backups": backups,
        }))

    target = root / "another/mc-test"
    history("lap", "local.zip")
    history("removed", "hidden.zip")
    assert "没有" in run("pull", target, "--preview", fail=True)
    run("pull", target, "--preview", "--from", "removed", fail=True)
    history("pc", "old.zip", "pc.zip")
    assert str(target / "pc.dat") in run("pull", target, "--preview")
    history("third", "old.zip", "third.zip")
    listing = run("list", target)
    assert all(v in listing for v in ("local.zip", "old.zip", "pc.zip", "third.zip"))
    assert "hidden.zip" not in listing and listing.index("pc.zip") < listing.index("old.zip")
    run("pull", target, "--preview", fail=True)
    run("pull", target, "--preview", "--backup", "old.zip", fail=True)
    selected = run("pull", target, "--preview", answer="2\n")
    assert "pc.zip" in selected and "old.zip" not in selected and str(target / "third.dat") in selected
    assert str(target / "pc.dat") in run("pull", target, "--preview", "--from", "pc", "--backup", "old.zip")
    assert str(target / "lap.dat") in run("pull", target, "--preview", "--from", "lap")
    (root / "backups/third/mc-test/third.zip").unlink()
    assert "third.zip  [缺失]" in run("list", target)
    run("pull", target, "--preview", "--from", "third", fail=True)
    assert not target.exists()

    source = world.rename(world.with_name("float copy"))
    run("map", source, "mc/../escape", fail=True)
    run("map", local, "mc/backup", fail=True)
    (root / "live/.stfolder").mkdir(parents=True)
    assert "Syncthing" in run("map", root / "live", "mc/live", fail=True)
    run("map", source, "mc/save1")
    run("map", target, "/mc/save1", fail=True)
    preview = run("push", "/mc/save1", "--preview")
    assert "/ludusavi/mc/save1/level.dat" in preview and str(local / "mc") in preview
    assert "session.lock" not in preview
    run("pull", "/mc/save1", fail=True)
    history("pc", "nested.zip", key="mc/save1")
    history("third", "other.zip", key="other/save1")
    listing = run("list", "/mc/save1")
    assert "nested.zip" in listing and "other.zip" not in listing
    run("unmap", "/mc/save1")
    assert (source / "level.dat").read_text() == "test"
    assert "未绑定" in run("pull", "/mc/save1", "--preview", fail=True)
    run("map", target, "/mc/save1")
    assert str(target / "pc.dat") in run("pull", "/mc/save1", "--preview")
    (local / "mc").symlink_to(root / "another", target_is_directory=True)
    assert "软链接" in run("list", "/mc/save1", fail=True)
    assert not target.exists()
