import json
import os
import shutil
import socket
import subprocess
import sys
import xml.etree.ElementTree as ET
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest import TestCase
from unittest.mock import patch

import easync

HERE = Path(__file__).resolve().parent
SCRIPT = HERE / "easync.py"
REPO = Path(subprocess.check_output(["git", "-C", str(HERE), "rev-parse", "--show-toplevel"], text=True).strip())


# --- 测试夹具 ---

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


def write_cfg(home, *, host, shares=None, peers=None, keep=3):
    if shares is None:
        shares = {
            "minecraft": {
                "mode": "zstd",
                "path": "Game/world",
                "hosts": ["pc", "hjl"],
                "ignorePatterns": ["session.lock"],
                "keep": keep,
            }
        }
    cfg = home / "easync.json"
    cfg.write_text(json.dumps({
        "hostName": host,
        "peers": peers or {},
        "managed": list(shares),
        "shares": shares,
    }))
    return cfg


def run(home, *args, fail=False, stdin="", extra_env=None):
    env = {**os.environ, "HOME": str(home), "PATH": f"{home / 'bin'}:{TOOL_PATH}"}
    if extra_env:
        env.update(extra_env)
    res = subprocess.run(
        [sys.executable, str(SCRIPT), str(home / "easync.json"), *args],
        input=stdin, capture_output=True, text=True, env=env,
    )
    assert (res.returncode != 0) == fail, (args, res.returncode, res.stdout, res.stderr)
    assert "Traceback" not in res.stderr and "Traceback" not in res.stdout, (res.stdout, res.stderr)
    return res.stdout + res.stderr


def stub_et(home, ok=True):
    b = home / "bin"
    b.mkdir(exist_ok=True)
    et = b / "easytier-cli"
    body = "[[ ${1:-} == peer ]] || exit 2\necho '| 10.144.144.1 | pc | Local |'" if ok else "echo 'Error: Connection refused' >&2\nexit 1"
    et.write_text(f"#!/usr/bin/env bash\n{body}\n")
    et.chmod(0o755)


def generate_device(directory):
    subprocess.run(["syncthing", "generate", "--no-port-probing", f"--home={directory}"],
                   check=True, capture_output=True)
    return subprocess.check_output(["syncthing", f"--home={directory}", "device-id"], text=True).strip()


def sync_stores(src, dst):
    s = ".local/share/easync"
    if (src / s).exists():
        shutil.copytree(src / s, dst / s, dirs_exist_ok=True)


# --- 状态与配对测试 ---

def test_standby_status():
    with TemporaryDirectory() as tmp:
        home = Path(tmp) / "lap"
        home.mkdir()
        stub_et(home, ok=True)
        write_cfg(home, host="lap", shares={})
        out = run(home)
        assert "10.144.144.1" in out and "没有启用的同步资源" in out

        stub_et(home, ok=False)
        out = run(home, fail=True)
        assert "[EasyTier]" in out and "[Syncthing]" in out


def test_local_pairing():
    cfg = {
        "peers": {"pc": "192.0.2.1", "hjl": "192.0.2.3"},
        "managed": ["codex", "world"],
        "shares": {
            "codex": {"mode": "direct", "hosts": ["pc"], "path": ".codex", "ignorePatterns": ["*.lock"]},
            "world": {"mode": "zstd", "hosts": ["pc", "hjl"], "path": "Game/world", "ignorePatterns": []},
        },
    }
    with TemporaryDirectory() as tmp:
        home = Path(tmp)
        peer_id = generate_device(home)
        pem = (home / "cert.pem").read_text()
    raw = peer_id.replace("-", "")
    raw = "".join(raw[i:i + 13] for i in range(0, 56, 14))
    conf = {
        "devices": [{"deviceID": "lap"}, {"deviceID": "legacy-intro", "name": "hjl", "introducedBy": "old"}],
        "folders": [{"id": "world"}, {"id": "personal"}],
    }

    def call(method, path, data=None, timeout=5):
        if path == "/rest/system/status":
            return {"myID": "lap"}
        if path == "/rest/svc/deviceid?id=" + raw:
            return {"id": peer_id}
        if path == "/rest/config/folders":
            assert method == "POST" and data["id"] == "codex" and not data["devices"]
            return
        if path.startswith("/rest/db/ignores?folder="):
            assert data == {"ignore": ["*.lock"]}
            return
        assert path == "/rest/config" and method in ("GET", "PUT")
        if method == "GET":
            return deepcopy(conf)
        conf.update(data)

    def command(cmd, host=None):
        easync.cmd_device(SimpleNamespace(cmd=cmd, host=host), home, cfg)

    def members(fid):
        return next(f["devices"] for f in conf["folders"] if f["id"] == fid)

    with patch.object(easync, "SyncthingAPI") as api, patch.object(easync.ssl, "get_server_certificate", return_value=pem) as tls:
        api.return_value.call.side_effect = call
        command("_configure")
        assert conf["devices"] == [{"deviceID": "lap"}]
        assert {f["id"] for f in conf["folders"]} == {"personal", "codex", "easync-world"}
        assert members("codex") == [{"deviceID": "lap"}]

        for name in ("unknown", "pc"):
            with patch("builtins.input", return_value="n"), TestCase().assertRaises(ValueError):
                command("pair", name)
        tls.assert_called_once_with(("192.0.2.1", 22000), timeout=5)

        with patch("builtins.input", return_value="y"):
            command("pair", "pc")
        assert {m["deviceID"] for m in members("codex")} == {"lap", peer_id}
        with TestCase().assertRaises(ValueError):
            easync.configure(api.return_value, home, cfg, "lap", "pc", "changed")

        cfg["peers"]["pc"] = "192.0.2.10"
        command("_configure")
        assert [d for d in conf["devices"] if d["deviceID"] == peer_id][0]["addresses"] == ["tcp://192.0.2.10:22000"]

        with patch("builtins.input", return_value="y"):
            command("unpair", "pc")
        assert members("codex") == [{"deviceID": "lap"}]
        assert conf["devices"] == [{"deviceID": "lap"}]


def test_live_status():
    with TemporaryDirectory() as tmp:
        home = Path(tmp) / "lap"
        home.mkdir()
        stub_et(home, ok=True)
        st_dir = home / ".local/state/syncthing"
        peer_id = generate_device(Path(tmp) / "peer")
        my_id = generate_device(st_dir)

        xml_path = st_dir / "config.xml"
        tree = ET.parse(xml_path)
        tree.find("./gui/apikey").text = r'k&ey"with\special'
        tree.write(xml_path)

        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        env = {"STGUIADDRESS": f"http://127.0.0.1:{port}"}
        write_cfg(home, host="lap", peers={"pc": "192.0.2.1"}, shares={
            "codex": {"mode": "direct", "path": "live-codex", "hosts": ["pc"], "ignorePatterns": ["*.tmp"], "keep": 3},
        })
        (home / "live-codex").mkdir()

        proc = subprocess.Popen(
            ["syncthing", "serve", f"--home={st_dir}", "--no-browser", f"--gui-address=127.0.0.1:{port}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            env={**os.environ, "PATH": TOOL_PATH},
        )
        try:
            run(home, "_configure", extra_env=env)
            assert run(home, "id", extra_env=env).strip() == my_id
            assert "尚未配对" in run(home, extra_env=env)

            api = easync.SyncthingAPI(home)
            api.gui_addr = env["STGUIADDRESS"]
            cfg = json.loads((home / "easync.json").read_text())
            easync.configure(api, home, cfg, my_id, "pc", peer_id)
            api.call("POST", "/rest/config/folders", {
                "id": "paused-dir", "label": "paused-dir", "path": str(Path(tmp) / "paused"),
                "paused": True, "fsWatcherEnabled": False,
                "devices": [{"deviceID": my_id}, {"deviceID": peer_id}],
            })
            (home / "live-codex/rollout.jsonl").write_text("{}\n")
            (home / "live-codex/ignored.tmp").touch()
            api.call("POST", "/rest/db/scan?folder=codex")

            out = run(home, extra_env=env)
            assert "codex" in out and "Up to Date (1 files)" in out
            assert "pc" in out and "offline" in out and "pending" in out
            assert "paused-dir  local: Paused" in out
        finally:
            proc.terminate()
            proc.wait(timeout=5)


# --- 快照交接、分叉与安全校验测试 ---

def test_archive_repair_and_retention():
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
            archive.unlink() if damage is None else archive.write_bytes(damage)
            assert "快照包" in run(home, "status", fail=True)
            run(home, "push")
            assert archive.read_bytes() == original and state.read_text() == version
            assert "clean" in run(home, "status", fail=True)

        shutil.rmtree(world)
        assert "工作目录不存在" in run(home, "status", fail=True)
        run(home, "pull")
        assert (world / "level.dat").read_text() == "v1"

        (store / f"{version}.json").unlink()
        for cmd in ("push", "pull", "status"):
            assert "本机版本" in run(home, cmd, fail=True)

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
            easync.prune_archives(store, records, ["a"], "a", 2)
            assert (store / f"{incoming}.tar.zst").exists()
            assert (store / f"{recent}.tar.zst").exists()
            assert not (store / f"{old}.tar.zst").exists()


def test_zstd_handoff_fork_rollback_guards():
    with TemporaryDirectory() as tmp:
        lap, pc = Path(tmp) / "lap", Path(tmp) / "pc"
        for h in (lap, pc):
            h.mkdir()
            stub_et(h, ok=True)
            write_cfg(h, host=h.name, keep=3)

        ext_lap = Path(tmp) / "disk-lap"
        ext_lap.mkdir()
        (lap / "Game").symlink_to(ext_lap)
        w_lap, w_pc = lap / "Game/world", pc / "Game/world"
        (w_lap / "DIM-1").mkdir(parents=True)
        (w_lap / ".stfolder").mkdir()
        (w_lap / "level.dat").write_text("v1")
        (w_lap / "session.lock").write_text("active-lock")

        # 1. 发布与拉取 + 幂等跳过
        run(lap, "push", "minecraft")
        assert "无新改动" in run(lap, "push", "minecraft")
        sync_stores(lap, pc)
        run(pc, "pull", "minecraft")
        assert (w_pc / "level.dat").read_text() == "v1" and (w_pc / "DIM-1").is_dir()
        assert not (w_pc / "session.lock").exists() and not (w_pc / ".stfolder").exists()

        # 2. 脏目录保护与原子整包替换
        (w_pc / "region").mkdir()
        (w_pc / "level.dat").write_text("v2-3hours")
        (w_pc / "region/r.1.0.mca").write_text("far-chunks")
        run(pc, "push", "minecraft")
        sync_stores(pc, lap)

        (w_lap / "level.dat").write_text("v1-accidental")
        (w_lap / "region").mkdir()
        (w_lap / "region/r.0.0.mca").write_text("spawn-5s")
        run(lap, "pull", "minecraft", stdin="n\n", fail=True)
        assert (w_lap / "level.dat").read_text() == "v1-accidental"

        run(lap, "pull", "minecraft", stdin="discard\n")
        assert (w_lap / "level.dat").read_text() == "v2-3hours"
        assert (w_lap / "region/r.1.0.mca").read_text() == "far-chunks"
        assert not (w_lap / "region/r.0.0.mca").exists()

        # 3. 离线分叉裁决
        (w_lap / "level.dat").write_text("v3-lap")
        run(lap, "push", "minecraft")
        (w_pc / "level.dat").write_text("v3-pc")
        run(pc, "push", "minecraft")
        sync_stores(lap, pc)
        sync_stores(pc, lap)

        assert "分叉" in run(lap, fail=True)
        run(lap, "pull", "minecraft", stdin="\n", fail=True)
        pc_ver = [l for l in run(pc, "list", "minecraft").splitlines() if "pc" in l and "*" in l][0].split()[0]
        lap_store = lap / ".local/share/easync/minecraft"
        before_zst = set(lap_store.glob("*.tar.zst"))
        run(lap, "pull", "minecraft", "--choose", pc_ver)
        assert set(lap_store.glob("*.tar.zst")) <= before_zst
        assert (w_lap / "level.dat").read_text() == "v3-pc"
        sync_stores(lap, pc)
        run(pc, "pull", "minecraft")
        assert (w_pc / "level.dat").read_text() == "v3-pc"

        # 4. 传输中缺失包报错 + keep=3 自动回收 + --choose 历史回滚
        (w_lap / "level.dat").write_text("v4-inflight")
        run(lap, "push", "minecraft")
        for jf in lap_store.glob("*.json"):
            shutil.copy2(jf, pc / ".local/share/easync/minecraft" / jf.name)
        assert "传输" in run(pc, "pull", "minecraft", fail=True)

        hashes = []
        for idx in range(5):
            (w_lap / "level.dat").write_text(f"gc-{idx}")
            hashes.append(run(lap, "push", "minecraft").strip().split()[-1])
        assert len(list(lap_store.glob("*.tar.zst"))) == 3
        for bad in ("", "invalid", hashes[0]):
            run(lap, "pull", "minecraft", "--choose", bad, "--discard-local", fail=True)
        run(lap, "pull", "minecraft", "--choose", hashes[-2])
        assert (w_lap / "level.dat").read_text() == "gc-3"

        # 5. 解压竞态、非空忽略项与内部软链拦截
        share = {"path": "Game/world", "ignorePatterns": ["session.lock", "*.local"], "keep": 3}
        args = SimpleNamespace(cmd="pull", choose=hashes[-1], discard_local=True)
        cfg = {"hostName": "lap"}
        extract = easync.tarfile.TarFile.extractall

        def concurrent_write(*a, **kw):
            extract(*a, **kw)
            (w_lap / "level.dat").write_text("concurrent")

        with patch.object(easync.tarfile.TarFile, "extractall", concurrent_write), TestCase().assertRaises(ValueError):
            easync.run_zstd_op(args, lap, cfg, "minecraft", share)
        assert (w_lap / "level.dat").read_text() == "concurrent"

        (w_lap / ".stversions").mkdir()
        for item in (w_lap / ".stversions/old", w_lap / "saved.local"):
            item.write_text("keep")
            with TestCase().assertRaises(ValueError):
                easync.run_zstd_op(args, lap, cfg, "minecraft", share)
            item.unlink()

        (w_lap / "evil").symlink_to("/etc/passwd")
        run(lap, "push", "minecraft", fail=True)


if __name__ == "__main__":
    test_standby_status()
    test_local_pairing()
    test_archive_repair_and_retention()
    test_zstd_handoff_fork_rollback_guards()
    test_live_status()
    print("test_easync.py OK")
