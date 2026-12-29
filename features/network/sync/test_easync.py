import json
import os
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
SCRIPT = HERE / "easync.py"
REPO = Path(subprocess.check_output(["git", "-C", str(HERE), "rev-parse", "--show-toplevel"], text=True).strip())


def ensure_tools():
    if shutil.which("syncthing"):
        return os.environ["PATH"]
    extra = subprocess.check_output(
        [
            "nix", "eval", "--offline", "--no-write-lock-file", "--raw",
            f"{REPO}#nixosConfigurations.lap.pkgs",
            "--apply", "p: p.lib.makeBinPath [p.syncthing p.coreutils]",
        ],
        text=True,
    ).strip()
    os.environ["PATH"] = f"{extra}:{os.environ['PATH']}"
    return os.environ["PATH"]


TOOL_PATH = ensure_tools()


def write_cfg(home, *, host, ready=False, has_id=True, keep=3):
    cfg = home / "easync.json"
    cfg.write_text(json.dumps({
        "hostName": host,
        "ready": ready,
        "hasIdentity": has_id,
        "sharePaths": ["Game/world", ".codex/sessions"],
        "zstdShares": {
            "minecraft": {
                "path": "Game/world",
                "ignorePatterns": ["session.lock"],
                "keep": keep,
            }
        },
    }))
    return cfg


def run(home, *args, fail=False, stdin="", extra_env=None):
    env = {**os.environ, "HOME": str(home), "PATH": f"{home / 'bin'}:{TOOL_PATH}"}
    if extra_env:
        env.update(extra_env)
    res = subprocess.run(
        [sys.executable, str(SCRIPT), str(home / "easync.json"), *args],
        input=stdin,
        capture_output=True,
        text=True,
        env=env,
    )
    assert (res.returncode != 0) == fail, (args, res.returncode, res.stdout, res.stderr)
    assert "Traceback" not in res.stderr and "Traceback" not in res.stdout, (res.stdout, res.stderr)
    return res.stdout + res.stderr


def stub_et(home, ok=True):
    b = home / "bin"
    b.mkdir(exist_ok=True)
    et = b / "easytier-cli"
    if ok:
        et.write_text("#!/usr/bin/env bash\n[[ ${1:-} == peer ]] || exit 2\necho '| 10.144.144.1 | pc | Local |'\n")
    else:
        et.write_text("#!/usr/bin/env bash\necho 'Error: Connection refused' >&2\nexit 1\n")
    et.chmod(0o755)


def test_standby_status():
    with TemporaryDirectory() as tmp:
        home = Path(tmp) / "lap"
        home.mkdir()
        stub_et(home, ok=True)

        # 1. Standby: no local identity yet -> exit 0 (EasyTier ok), clear message
        write_cfg(home, host="lap", ready=False, has_id=False)
        out = run(home)
        assert "10.144.144.1" in out and "尚未生成身份" in out

        # 2. Standby: local identity ready, 0 paired peers -> exit 0, clear message
        write_cfg(home, host="lap", ready=False, has_id=True)
        out = run(home)
        assert "本机身份已就绪" in out and "未启动" in out

        # 3. EasyTier down + standby -> exit non-zero, still prints both sections
        stub_et(home, ok=False)
        out = run(home, fail=True)
        assert "[EasyTier]" in out and "[Syncthing]" in out


def test_live_status():
    with TemporaryDirectory() as tmp:
        home = Path(tmp) / "lap"
        home.mkdir()
        stub_et(home, ok=True)
        write_cfg(home, host="lap", ready=True, has_id=True)
        st_dir = home / ".local/state/syncthing"
        peer_dir = Path(tmp) / "peer"
        subprocess.run(["syncthing", "generate", f"--home={peer_dir}"], check=True, capture_output=True)
        peer_id = subprocess.check_output(["syncthing", f"--home={peer_dir}", "device-id"], text=True).strip()
        subprocess.run(["syncthing", "generate", f"--home={st_dir}"], check=True, capture_output=True)
        my_id = subprocess.check_output(["syncthing", f"--home={st_dir}", "device-id"], text=True).strip()

        # Inject special characters into API key to verify XML decoding & header safety
        xml_path = st_dir / "config.xml"
        tree = ET.parse(xml_path)
        custom_key = r'k&ey"with\special'
        tree.find("./gui/apikey").text = custom_key
        tree.write(xml_path)

        sock = Path(tmp) / "st.sock"
        proc = subprocess.Popen(
            ["syncthing", "serve", f"--home={st_dir}", "--no-browser", f"--gui-address=unix://{sock}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            env={**os.environ, "PATH": TOOL_PATH},
        )
        try:
            for _ in range(50):
                if sock.exists():
                    break
                import time
                time.sleep(0.1)
            assert sock.exists()

            world = Path(tmp) / "live-world"
            world.mkdir()
            import http.client, socket

            class UConn(http.client.HTTPConnection):
                def connect(self):
                    self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                    self.sock.connect(str(sock))

            def post(path, payload):
                c = UConn("syncthing.local")
                c.request("POST", path, body=json.dumps(payload).encode(),
                          headers={"X-API-Key": custom_key, "Content-Type": "application/json"})
                r = c.getresponse()
                r.read()
                assert r.status == 200, r.status

            post("/rest/config/devices", {"deviceID": peer_id, "name": "pc", "addresses": ["tcp://10.144.144.1:22000"]})
            post("/rest/config/folders", {
                "id": "codex", "label": "codex", "path": str(world),
                "fsWatcherEnabled": False,
                "devices": [{"deviceID": my_id}, {"deviceID": peer_id}],
            })
            post("/rest/config/folders", {
                "id": "paused-dir", "label": "paused-dir", "path": str(Path(tmp) / "paused"),
                "paused": True, "fsWatcherEnabled": False,
                "devices": [{"deviceID": my_id}, {"deviceID": peer_id}],
            })
            (world / "rollout.jsonl").write_text("{}\n")
            post("/rest/db/scan?folder=codex", {})

            out = run(home, extra_env={"STGUIADDRESS": f"unix://{sock}"})
            assert "codex" in out and "Up to Date (1 files)" in out
            assert "pc" in out and "offline" in out and "pending" in out
            assert "paused-dir  local: Paused" in out
        finally:
            proc.terminate()
            proc.wait(timeout=5)


def sync_stores(src, dst):
    s = ".local/share/easync"
    if (src / s).exists():
        shutil.copytree(src / s, dst / s, dirs_exist_ok=True)


def test_archive_repair():
    with TemporaryDirectory() as tmp:
        home = Path(tmp)
        stub_et(home)
        write_cfg(home, host="lap")
        world = home / "Game/world"
        world.mkdir(parents=True)
        (world / "level.dat").write_text("v1")
        run(home, "push")
        store = home / ".local/share/easync/minecraft"
        state = home / ".local/state/easync/minecraft.head"
        version = state.read_text()
        archive, = store.glob("*.tar.zst")
        original = archive.read_bytes()
        for damage in (None, b"broken"):
            if damage is None:
                archive.unlink()
            else:
                archive.write_bytes(damage)
            assert "快照包" in run(home, "status", fail=True)
            run(home, "push")
            assert archive.read_bytes() == original and state.read_text() == version
        shutil.rmtree(world)
        assert "工作目录不存在" in run(home, "status")
        run(home, "pull")
        assert (world / "level.dat").read_text() == "v1"
        (store / f"{version}.json").unlink()
        for cmd in ("push", "pull", "status"):
            assert "本机版本" in run(home, cmd, fail=True)
        assert state.read_text() == version and not list(store.glob("*.json"))


def test_archive_retention():
    from easync import prune_archives

    with TemporaryDirectory() as tmp:
        store = Path(tmp)
        old, recent, head, incoming = [str(i) * 64 for i in range(4)]
        for stamp in ("1", "2"):
            records = {
                "z": dict(archive=old, parents=[], time=stamp),
                "b": dict(archive=recent, parents=["z"], time="1"),
                "a": dict(archive=head, parents=["b"], time="1"),
            }
            for blob in (old, recent, head, incoming):
                (store / f"{blob}.tar.zst").touch()
            prune_archives(store, records, ["a"], "a", 2)
            assert (store / f"{incoming}.tar.zst").exists()
            assert (store / f"{recent}.tar.zst").exists()
            assert not (store / f"{old}.tar.zst").exists()


def test_zstd_handoff_dirty_fork_gc_restore():
    with TemporaryDirectory() as tmp:
        lap, pc = Path(tmp) / "lap", Path(tmp) / "pc"
        for h in (lap, pc):
            h.mkdir()
            stub_et(h, ok=True)
            write_cfg(h, host=h.name, ready=False, has_id=True, keep=3)

        # Symlinked parent ~/Game -> external disk directory
        ext_lap = Path(tmp) / "disk-lap"
        ext_lap.mkdir()
        (lap / "Game").symlink_to(ext_lap)
        w_lap = lap / "Game/world"
        w_pc = pc / "Game/world"
        (w_lap / "DIM-1").mkdir(parents=True)
        (w_lap / ".stfolder").mkdir()
        (w_lap / "level.dat").write_text("v1")
        (w_lap / "session.lock").write_text("active-lock")

        # 1. Push v1 + idempotent unchanged push
        run(lap, "push", "minecraft")
        assert "unchanged" in run(lap, "push", "minecraft").lower() or "无新改动" in run(lap, "push", "minecraft")
        sync_stores(lap, pc)
        run(pc, "pull", "minecraft")
        assert (w_pc / "level.dat").read_text() == "v1"
        assert (w_pc / "DIM-1").is_dir()
        assert not (w_pc / "session.lock").exists()
        assert not (w_pc / ".stfolder").exists()

        # 2. Forgot handoff -> pc pushes v2, lap accidentally opens old v1 for 5s -> pull blocks splicing!
        (w_pc / "region").mkdir()
        (w_pc / "level.dat").write_text("v2-3hours")
        (w_pc / "region/r.1.0.mca").write_text("far-chunks")
        run(pc, "push", "minecraft")
        sync_stores(pc, lap)

        (w_lap / "level.dat").write_text("v1-accidental-5s")
        (w_lap / "region").mkdir()
        (w_lap / "region/r.0.0.mca").write_text("spawn-5s")
        st = run(lap)
        assert "[Snapshots]" in st and "minecraft" in st
        run(lap, "pull", "minecraft", stdin="n\n", fail=True)
        assert (w_lap / "level.dat").read_text() == "v1-accidental-5s"

        # Confirming discard replaces whole world atomically (no leftover r.0.0.mca!)
        run(lap, "pull", "minecraft", stdin="discard\n")
        assert (w_lap / "level.dat").read_text() == "v2-3hours"
        assert (w_lap / "region/r.1.0.mca").read_text() == "far-chunks"
        assert not (w_lap / "region/r.0.0.mca").exists()

        # 3. Offline fork (both push) -> whole-world choice without duplicating .tar.zst
        (w_lap / "level.dat").write_text("v3-lap")
        run(lap, "push", "minecraft")
        (w_pc / "level.dat").write_text("v3-pc")
        run(pc, "push", "minecraft")
        sync_stores(lap, pc)
        sync_stores(pc, lap)

        assert "fork" in run(lap).lower() or "分叉" in run(lap)
        run(lap, "pull", "minecraft", stdin="\n", fail=True)
        pc_lines = [l for l in run(pc, "list", "minecraft").splitlines() if "pc" in l and "*" in l]
        assert len(pc_lines) == 1
        pc_ver = pc_lines[0].split()[0]
        lap_store = lap / ".local/share/easync/minecraft"
        before_zst = set(lap_store.glob("*.tar.zst"))
        run(lap, "pull", "minecraft", "--choose", pc_ver)
        assert set(lap_store.glob("*.tar.zst")) <= before_zst
        assert (w_lap / "level.dat").read_text() == "v3-pc"
        sync_stores(lap, pc)
        run(pc, "pull", "minecraft")
        assert (w_pc / "level.dat").read_text() == "v3-pc"

        # 4. In-flight Syncthing transfer (.json arrived before .tar.zst) -> clean error
        (w_lap / "level.dat").write_text("v4-inflight")
        run(lap, "push", "minecraft")
        for jf in lap_store.glob("*.json"):
            shutil.copy2(jf, pc / ".local/share/easync/minecraft" / jf.name)
        err = run(pc, "pull", "minecraft", fail=True)
        assert "传输" in err
        sync_stores(lap, pc)
        run(pc, "pull", "minecraft")
        assert (w_pc / "level.dat").read_text() == "v4-inflight"

        # 5. Keep=3 automatic GC + restore retained snapshot + reject pruned snapshot
        hashes = []
        for idx in range(5):
            (w_lap / "level.dat").write_text(f"gc-{idx}")
            out = run(lap, "push", "minecraft")
            hashes.append(out.strip().split()[-1])
        assert len(list(lap_store.glob("*.tar.zst"))) == 3
        run(lap, "restore", "minecraft", hashes[0], fail=True)
        run(lap, "restore", "minecraft", hashes[-2])
        assert (w_lap / "level.dat").read_text() == "gc-3"

        # 6. Internal symlink inside save tree is rejected
        (w_lap / "evil").symlink_to("/etc/passwd")
        run(lap, "push", "minecraft", fail=True)


def test_choose_restore_export():
    import easync

    with TemporaryDirectory() as tmp:
        home = Path(tmp)
        write_cfg(home, host="lap")
        world = home / "Game/world"
        world.mkdir(parents=True)
        data = world / "level.dat"
        data.write_text("old")
        run(home, "push", "minecraft")
        state = home / ".local/state/easync/minecraft.head"
        store = home / ".local/share/easync/minecraft"
        old = state.read_text().strip()
        data.write_text("new")
        run(home, "push", "minecraft")
        current = state.read_text()
        for prefix in ("", "invalid", old):
            run(home, "pull", "minecraft", "--choose", prefix, "--discard-local", fail=True)
        run(home, "pull", "minecraft", "--choose", current[:12])

        rec = json.loads((store / f"{old}.json").read_text())
        easync.publish_record(store, "pc", [old], rec["archive"], rec["tree"])
        before = set(store.iterdir())
        assert "分叉" in run(home, "restore", "minecraft", old, fail=True)
        dest = home / "copy"
        run(home, "export", "minecraft", old[:12], dest)
        assert (dest / "level.dat").read_text() == "old"
        alias = home / "alias"
        alias.symlink_to(world)
        broken = home / "broken"
        broken.symlink_to(home / "absent")
        for target in (dest, data, broken, alias / "copy", store.parent / "copy", state.parent / "copy",
                       home / ".codex/sessions/copy", home / ".local/state/syncthing/copy"):
            run(home, "export", "minecraft", current, target, fail=True)
        assert broken.is_symlink() and not (home / "absent").exists()
        assert (dest / "level.dat").read_text() == "old"
        assert state.read_text() == current and set(store.iterdir()) == before
        assert data.read_text() == "new"
        (store / f"{rec['archive']}.tar.zst").write_bytes(b"damaged")
        assert "校验失败" in run(home, "export", "minecraft", old, home / "bad", fail=True)
        assert not (home / "bad").exists()


def test_restore_local_changes():
    import easync
    from types import SimpleNamespace
    from unittest.mock import patch

    with TemporaryDirectory() as tmp:
        home = Path(tmp)
        share = {"path": "world", "ignorePatterns": ["session.lock", "*.local"]}
        world = home / "world"
        world.mkdir()
        data = world / "level.dat"
        data.write_text("snapshot")
        args = SimpleNamespace(cmd="push", discard_local=True)
        cfg = {"hostName": "lap"}
        easync.run_zstd_op(args, home, cfg, "world", share)
        args.cmd = "restore"
        args.version = (home / ".local/state/easync/world.head").read_text().strip()

        def blocked(message):
            try:
                easync.run_zstd_op(args, home, cfg, "world", share)
            except ValueError as exc:
                assert message in str(exc), exc
            else:
                raise AssertionError("restore unexpectedly succeeded")

        data.write_text("current")
        extract = easync.tarfile.TarFile.extractall

        def concurrent_write(*args, **kwargs):
            extract(*args, **kwargs)
            data.write_text("concurrent")

        with patch.object(easync.tarfile.TarFile, "extractall", concurrent_write):
            blocked("解压期间")
        assert data.read_text() == "concurrent"
        (world / ".stversions").mkdir()
        for item in (world / ".stversions/old", world / "saved.local"):
            item.write_text("history")
            blocked(item.relative_to(world).parts[0])
            assert item.read_text() == "history"
            item.unlink()

        mv = subprocess.run

        def during_exchange(*args, **kwargs):
            (world / "late.local").write_text("late")
            return mv(*args, **kwargs)

        with patch.object(easync.subprocess, "run", during_exchange):
            blocked("旧副本已保留")
        assert next(home.glob(".easync-*/late.local")).read_text() == "late"


if __name__ == "__main__":
    test_archive_repair()
    test_archive_retention()
    test_standby_status()
    test_zstd_handoff_dirty_fork_gc_restore()
    test_choose_restore_export()
    test_restore_local_changes()
    test_live_status()
    print("test_easync.py OK")
