import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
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


def generate_device(directory, *, listen_port=None, listen_ip="127.0.0.1"):
    subprocess.run(["syncthing", "generate", "--no-port-probing", f"--home={directory}"],
                   check=True, capture_output=True)
    xml_path = directory / "config.xml"
    tree = ET.parse(xml_path)
    if listen_port is not None:
        tree.find("./options/listenAddress").text = f"tcp://{listen_ip}:{listen_port}"
        for tag in ("globalAnnounceEnabled", "localAnnounceEnabled", "relaysEnabled", "natEnabled"):
            tree.find(f"./options/{tag}").text = "false"
        tree.find("./options/reconnectionIntervalS").text = "1"
        tree.write(xml_path)
    return subprocess.check_output(["syncthing", f"--home={directory}", "device-id"], text=True).strip()


def free_port(ip="127.0.0.1"):
    with socket.socket() as s:
        s.bind((ip, 0))
        return s.getsockname()[1]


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
        assert easync.watch(home, json.loads((home / "easync.json").read_text())) == 0
        for removed in (("id",), ("pair", "pc"), ("unpair", "pc")):
            run(home, *removed, fail=True)

        stub_et(home, ok=False)
        out = run(home, fail=True)
        assert "[EasyTier]" in out and "[Syncthing]" in out


def test_local_pairing():
    cfg = {
        "peers": {"pc": "192.0.2.1", "hjl": "192.0.2.3"},
        "managed": ["codex", "world"],
        "shares": {
            "codex": {"mode": "direct", "hosts": ["pc", "hjl"], "path": ".codex", "ignorePatterns": ["*.lock"]},
            "world": {"mode": "zstd", "hosts": ["pc", "hjl"], "path": "Game/world", "ignorePatterns": []},
        },
    }
    with TemporaryDirectory() as tmp:
        home = Path(tmp) / "lap"
        home.mkdir()
        pems = {}
        peer_ids = []
        for idx in range(2):
            d = Path(tmp) / f"peer{idx}"
            peer_ids.append(generate_device(d))
            pems[peer_ids[-1]] = (d / "cert.pem").read_text()

        raw_map = {}
        for pid in peer_ids:
            raw = pid.replace("-", "")
            raw_map["".join(raw[i:i + 13] for i in range(0, 56, 14))] = pid

        conf = {
            "devices": [{"deviceID": "lap"}, {"deviceID": "legacy-intro", "name": "hjl", "introducedBy": "old"}],
            "folders": [{"id": "world"}, {"id": "personal"}],
        }
        conns = {}
        puts = 0
        probed = []
        probe_behavior = {"192.0.2.1": None, "192.0.2.3": None}

        def fake_cert(addr, timeout=2):
            probed.append((addr, timeout))
            val = probe_behavior.get(addr[0])
            if isinstance(val, Exception):
                raise val
            if val is None:
                raise TimeoutError("offline")
            return pems[val]

        def call(method, path, data=None, timeout=5):
            nonlocal puts
            if path == "/rest/system/connections":
                return {"connections": deepcopy(conns)}
            if path.startswith("/rest/svc/deviceid?id="):
                return {"id": raw_map[path.split("=", 1)[1]]}
            assert path == "/rest/config" and method in ("GET", "PUT")
            if method == "GET":
                return deepcopy(conf)
            puts += 1
            conf.update(data)

        api = SimpleNamespace(call=call)

        def members(fid):
            return next(f["devices"] for f in conf["folders"] if f["id"] == fid)

        with patch.object(easync.ssl, "get_server_certificate", side_effect=fake_cert):
            # 1. 初始清理 legacy introducedBy 并保留非托管目录，落盘 .stignore + .stfolder 后单次 PUT
            easync.configure(api, home, cfg, "lap")
            assert conf["devices"] == [{"deviceID": "lap"}]
            assert {f["id"] for f in conf["folders"]} == {"personal", "codex", "easync-world"}
            assert members("codex") == [{"deviceID": "lap"}]
            assert (home / ".codex/.stignore").read_text() == "*.lock\n"
            assert (home / ".codex/.stfolder").is_dir()
            assert puts == 1

            # 2. 对端上线自动配对（hjl 仍离线）
            probe_behavior["192.0.2.1"] = peer_ids[0]
            easync.configure(api, home, cfg, "lap")
            assert {d["deviceID"] for d in conf["devices"]} == {"lap", peer_ids[0]}
            assert {m["deviceID"] for m in members("codex")} == {"lap", peer_ids[0]}
            assert {m["deviceID"] for m in members("easync-world")} == {"lap", peer_ids[0]}
            assert puts == 2

            # 3. 已连接跳过探测 + 配置无变更跳过冗余 PUT
            probed.clear()
            conf["devices"].reverse()
            conf["folders"].reverse()
            members("codex").reverse()
            conns[peer_ids[0]] = {"connected": True}
            easync.configure(api, home, cfg, "lap")
            assert probed == [(("192.0.2.3", 22000), 2)]
            assert puts == 2

            # 4. 离线保留已有配对 + 重复同名仅保留第一个
            conns.clear()
            probe_behavior["192.0.2.1"] = TimeoutError("offline")
            conf["devices"].append({"deviceID": "dup-pc", "name": "pc"})
            easync.configure(api, home, cfg, "lap")
            assert [d["deviceID"] for d in conf["devices"]] == ["lap", peer_ids[0]]
            assert puts == 3
            easync.configure(api, home, cfg, "lap")
            assert puts == 3

            # 5. 对端重装换证（同 IP 返回新证书）自动换绑
            probe_behavior["192.0.2.1"] = peer_ids[1]
            easync.configure(api, home, cfg, "lap")
            assert {d["deviceID"] for d in conf["devices"]} == {"lap", peer_ids[1]}
            assert {m["deviceID"] for m in members("codex")} == {"lap", peer_ids[1]}
            assert {m["deviceID"] for m in members("easync-world")} == {"lap", peer_ids[1]}

            # 6. 两个主机意外返回相同 deviceID 拒绝冲突
            probe_behavior["192.0.2.3"] = peer_ids[1]
            with TestCase().assertRaises(ValueError):
                easync.configure(api, home, cfg, "lap")

            # 7. 从 Nix 移除主机后自动撤权
            probe_behavior.pop("192.0.2.3")
            cfg["peers"].pop("hjl")
            cfg["peers"].pop("pc")
            easync.configure(api, home, cfg, "lap")
            assert conf["devices"] == [{"deviceID": "lap"}]
            assert members("codex") == [{"deviceID": "lap"}]
            assert members("easync-world") == [{"deviceID": "lap"}]


def test_status_is_read_only():
    replies = {
        "/rest/system/status": {"myID": "lap"},
        "/rest/system/connections": {"connections": {}},
        "/rest/config/devices": [{"deviceID": "lap"}],
        "/rest/config/folders": [{"id": "codex"}],
        "/rest/stats/folder": {},
        "/rest/db/status?folder=codex": {"state": "idle", "localFiles": 1},
    }
    cfg = {"shares": {"codex": {"mode": "direct"}}, "peers": {}}
    with TemporaryDirectory() as tmp, \
         patch.object(subprocess, "run", return_value=SimpleNamespace(returncode=0, stdout="")), \
         patch.object(easync.SyncthingAPI, "call", side_effect=lambda method, path, **kw: replies.get(path)) as call:
        assert easync.cmd_status(Path(tmp), cfg) == 0
        call.assert_any_call("GET", "/rest/db/status?folder=codex")
        assert all(req.args[0] == "GET" for req in call.call_args_list), call.call_args_list


def test_reconcile_and_reset():
    with TemporaryDirectory() as tmp:
        home = Path(tmp)
        cfg = {
            "peers": {"pc": "192.0.2.1"},
            "managed": ["notes", "world"],
            "shares": {
                k: {"mode": "direct", "path": k, "hosts": ["pc"], "ignorePatterns": []}
                for k in ("notes", "world")
            },
        }
        conf = {"devices": [{"deviceID": "lap"}], "folders": [{"id": "personal"}]}
        writes = []
        fail_restore = False

        def call(method, path, data=None):
            if path == "/rest/system/status":
                return {"myID": "lap"}
            if path == "/rest/system/connections":
                return {"connections": {"pc": {"connected": True}}}
            assert path == "/rest/config"
            if method == "GET":
                return deepcopy(conf)
            if fail_restore and any(f["id"] == "world" for f in data["folders"]):
                raise TimeoutError("restore")
            writes.append(deepcopy(data))
            conf.update(deepcopy(data))

        api = SimpleNamespace(call=call)
        easync.configure(api, home, cfg, "lap", discovered={"pc": "pc"})
        conf["devices"][1]["paused"] = True
        easync.configure(api, home, cfg, "lap", discovered={"pc": "pc"})
        assert conf["devices"][1]["paused"]

        cfg["managed"].remove("notes")
        del cfg["shares"]["notes"]
        easync.configure(api, home, cfg, "lap")
        assert {f["id"] for f in conf["folders"]} == {"personal", "world"}
        assert (home / "notes").is_dir()

        args = SimpleNamespace(id="world")
        with patch.object(easync, "SyncthingAPI", return_value=api):
            easync.cmd_reset(args, home, cfg)
            assert conf["devices"][1]["paused"]
            conf["devices"][1]["paused"] = False
            (home / "world").rename(home / "saved")
            (home / "world").touch()
            writes.clear()
            with TestCase().assertRaises(OSError):
                easync.cmd_reset(args, home, cfg)
            assert not writes

            (home / "world").unlink()
            fail_restore = True
            with TestCase().assertRaisesRegex(TimeoutError, "restore"):
                easync.cmd_reset(args, home, cfg)
            assert not conf["devices"][1]["paused"]


def test_direct_recovery_guards():
    with TemporaryDirectory() as tmp:
        home = Path(tmp)
        write_cfg(home, host="lap")
        for cmd in ("pause", "resume", "restore"):
            run(home, cmd, fail=True)
            assert "未知同步资源" in run(home, cmd, "missing", fail=True)
        assert "direct" in run(home, "restore", "minecraft", fail=True)
        world = home / "world"
        (world / ".stfolder").mkdir(parents=True)
        (world / "level.dat").write_text("local")
        share = {"path": "world", "mode": "direct", "hosts": ["pc"], "ignorePatterns": ["session.lock"]}
        old = "2026-01-01T10:00:00+08:00"
        new = "2026-01-01T04:00:00Z"
        versions = {name: [{"versionTime": ts, "size": 4} for ts in (old, new)]
                    for name in ("level.dat", "region/a.mca", "session.lock")}
        posts = []

        def call(method, path, data=None, **kw):
            if path == "/rest/config/folders/minecraft":
                return {"path": str(world), "paused": False}
            assert path == "/rest/folder/versions?folder=minecraft"
            if method == "GET":
                return versions
            posts.append(data)
            return {"region/a.mca": "disk full"}

        api = SimpleNamespace(call=call)
        with patch("builtins.input", return_value="restore"), TestCase().assertRaisesRegex(ValueError, "disk full"):
            easync.restore_versions(api, home, "minecraft", share, None)
        assert posts == [{"region/a.mca": new}]
        posts.clear()

        def concurrent_write(prompt):
            (world / "region").mkdir()
            (world / "region/a.mca").write_text("new data")
            return "restore"

        with patch("builtins.input", concurrent_write), TestCase().assertRaises(ValueError):
            easync.restore_versions(api, home, "minecraft", share, None)
        assert not posts

        # 模拟 Syncthing 按秒命名归档，回滚时会先归档当前文件。
        now = easync.datetime.fromisoformat(new).timestamp() + 0.25

        def advance(delay):
            nonlocal now
            now += delay

        def restore(method, path, data=None, **kw):
            if method == "GET":
                return call(method, path)
            assert int(now) > easync.datetime.fromisoformat(new).timestamp()
            assert data == {"level.dat": new}
            return {}

        with patch("builtins.input", side_effect=["1", "restore"]), patch.object(time, "time", lambda: now), \
             patch.object(time, "sleep", advance), patch.object(easync, "try_rescan"):
            easync.restore_versions(SimpleNamespace(call=restore), home, "minecraft", share, "level.dat")


def test_live_status():
    with TemporaryDirectory() as tmp:
        home = Path(tmp) / "lap"
        home.mkdir()
        stub_et(home, ok=True)
        st_dir = home / ".local/state/syncthing"
        peer_id = generate_device(Path(tmp) / "peer", listen_port=free_port())
        my_id = generate_device(st_dir, listen_port=free_port())

        xml_path = st_dir / "config.xml"
        tree = ET.parse(xml_path)
        tree.find("./gui/apikey").text = r'k&ey"with\special'
        tree.write(xml_path)

        port = free_port()
        env = {"STGUIADDRESS": f"http://127.0.0.1:{port}"}
        write_cfg(home, host="lap", peers={"pc": "192.0.2.1"}, shares={
            "codex": {"mode": "direct", "path": "live-codex", "hosts": ["pc"], "ignorePatterns": ["*.tmp"], "keep": 3},
            "mc": {"mode": "zstd", "path": "world", "hosts": ["pc"], "ignorePatterns": [], "keep": 3},
        })
        (home / "live-codex").mkdir()

        proc = subprocess.Popen(
            ["syncthing", "serve", f"--home={st_dir}", "--no-browser", f"--gui-address=127.0.0.1:{port}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            env={**os.environ, "PATH": TOOL_PATH},
        )
        try:
            api = easync.SyncthingAPI(home, retries=40)
            api.gui_addr = env["STGUIADDRESS"]
            cfg = json.loads((home / "easync.json").read_text())
            assert api.call("GET", "/rest/system/status")["myID"] == my_id
            easync.configure(api, home, cfg, my_id, discovered={})
            out = run(home, extra_env=env)
            assert "Peers:" in out and "pc  192.0.2.1  pending  待上线自动配对" in out

            easync.configure(api, home, cfg, my_id, discovered={"pc": peer_id})
            with patch.object(api, "call", wraps=api.call) as calls:
                easync.configure(api, home, cfg, my_id, discovered={"pc": peer_id})
                assert all(c.args[0] == "GET" for c in calls.call_args_list)
            api.call("POST", "/rest/config/folders", {
                "id": "paused-dir", "label": "paused-dir", "path": str(Path(tmp) / "paused"),
                "paused": True, "fsWatcherEnabled": False,
                "devices": [{"deviceID": my_id}, {"deviceID": peer_id}],
            })
            (home / "live-codex/rollout.jsonl").write_text("{}\n")
            (home / "live-codex/ignored.tmp").touch()
            api.call("POST", "/rest/db/scan?folder=codex")

            out = run(home, extra_env=env)
            assert f"pc  192.0.2.1  offline  {peer_id[:7]}" in out
            assert "Folders:" in out and "codex" in out and "Up to Date (1 files)" in out
            assert "pc" in out and "offline" in out and "pending" in out
            assert "paused-dir  local    Paused" in out

            for cmd in ("pause", "resume"):
                run(home, cmd, "mc", extra_env=env)
                assert api.call("GET", "/rest/config/folders/easync-mc")["paused"] == (cmd == "pause")
                assert not api.call("GET", "/rest/config/folders/codex")["paused"]
                assert api.call("GET", "/rest/config/folders/paused-dir")["paused"]
        finally:
            proc.terminate()
            proc.wait(timeout=15)


class _StopWatch(BaseException):
    pass


def test_watch_retries_unpaired_peers():
    conf = {"devices": [{"deviceID": "lap"}, {"deviceID": "old", "name": "hjl"}], "folders": []}
    waits = []

    def call(method, path, data=None):
        if path == "/rest/config":
            if method == "PUT":
                conf.update(deepcopy(data))
            return deepcopy(conf)
        if path == "/rest/system/status":
            return {"myID": "lap"}
        if path == "/rest/system/connections":
            return {"connections": {}}
        return [] if path.startswith("/rest/events?") else {}

    def discover(api, peers):
        if waits:
            assert set(peers) == {"pc"}  # 已配对但离线的 hjl 不应被定时探测
        return {"pc": "new"} if len(waits) >= 2 else {}

    def wait(readers, writers, errors, timeout):
        if len(waits) == 4:
            raise _StopWatch()
        waits.append(timeout)
        return ([] if len(waits) == 1 else [readers[0]]), [], []

    resp = SimpleNamespace(status=200, read=lambda: b"[]", close=lambda: None)
    conn = SimpleNamespace(sock=object(), getresponse=lambda: resp, close=lambda: None)
    api = SimpleNamespace(call=call, open_get=lambda path, timeout: conn)
    with TemporaryDirectory() as tmp, patch.object(easync, "SyncthingAPI", return_value=api), \
         patch.object(easync, "discover_peers", side_effect=discover), \
         patch.object(easync.time, "monotonic", side_effect=lambda: sum(waits)), \
         patch.object(easync.select, "select", side_effect=wait):
        home = Path(tmp)
        cfg = json.loads(write_cfg(home, host="lap", peers={"pc": "192.0.2.1", "hjl": "192.0.2.3"}).read_text())
        with TestCase().assertRaises(_StopWatch):
            easync.watch(home, cfg, delays=())

    assert {d["deviceID"] for d in conf["folders"][0]["devices"]} == {"lap", "old", "new"}
    assert 0 < waits[0] < waits[1] < waits[2] == waits[3]


def test_live_watch_events_and_sigusr1():
    with TemporaryDirectory() as tmp:
        lap = Path(tmp) / "lap"
        pc_st = Path(tmp) / "pc-st"
        lap_st = lap / ".local/state/syncthing"
        lap.mkdir()
        (lap / "live-codex").mkdir()
        stub_et(lap, ok=True)

        lap_sync, lap_gui = free_port(), free_port()
        pc_sync, pc_gui = free_port(), free_port()
        lap_id = generate_device(lap_st, listen_port=lap_sync)
        pc_id = generate_device(pc_st, listen_port=pc_sync)

        write_cfg(lap, host="lap", peers={"pc": "127.0.0.1"}, shares={
            "codex": {"mode": "direct", "path": "live-codex", "hosts": ["pc"], "ignorePatterns": [], "keep": 3},
        })
        cfg = json.loads((lap / "easync.json").read_text())

        lap_proc = subprocess.Popen(
            ["syncthing", "serve", f"--home={lap_st}", "--no-browser", f"--gui-address=127.0.0.1:{lap_gui}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            env={**os.environ, "PATH": TOOL_PATH},
        )
        pc_proc = subprocess.Popen(
            ["syncthing", "serve", f"--home={pc_st}", "--no-browser", f"--gui-address=127.0.0.1:{pc_gui}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            env={**os.environ, "PATH": TOOL_PATH},
        )
        try:
            lap_api = easync.SyncthingAPI(lap, retries=40)
            lap_api.gui_addr = f"http://127.0.0.1:{lap_gui}"
            pc_api = easync.SyncthingAPI(Path(tmp) / "pc", retries=40)
            pc_api.conf_dir = pc_st
            pc_api.gui_addr = f"http://127.0.0.1:{pc_gui}"
            assert lap_api.call("GET", "/rest/system/status")["myID"] == lap_id
            assert pc_api.call("GET", "/rest/system/status")["myID"] == pc_id

            state = {"mode": "fail", "configures": 0, "stop": False, "err": None}
            orig_configure = easync.configure
            orig_open_get = easync.SyncthingAPI.open_get
            events_listening = threading.Event()

            def wrapped_configure(api, home, c, my_id, discovered=None):
                if state["stop"]:
                    raise _StopWatch()
                res = orig_configure(api, home, c, my_id, discovered=discovered)
                state["configures"] += 1
                return res

            def wrapped_open_get(self, path, timeout=5):
                conn = orig_open_get(self, path, timeout=timeout)
                if path.startswith("/rest/events?since="):
                    events_listening.set()
                return conn

            pc_pem = (pc_st / "cert.pem").read_text()

            def fake_fetch(ip, timeout=2):
                if state["mode"] == "ok" and ip == "127.0.0.1":
                    return pc_pem
                raise TimeoutError("offline")

            def wait_until(pred, timeout=10.0):
                deadline = time.monotonic() + timeout
                while time.monotonic() < deadline:
                    if pred():
                        return
                    time.sleep(0.05)
                raise AssertionError("timed out waiting for condition")

            def has_pc():
                return any(d["deviceID"] == pc_id for d in lap_api.call("GET", "/rest/config/devices"))

            def driver():
                try:
                    wait_until(lambda: state["configures"] >= 1 and events_listening.is_set())
                    assert not has_pc()

                    # 1. pc 发起连接触发真实 PendingDevicesChanged/DeviceRejected 事件并完成自动配对
                    state["mode"] = "ok"
                    pc_conf = pc_api.call("GET", "/rest/config")
                    pc_conf["devices"].append({
                        "deviceID": lap_id, "name": "lap",
                        "addresses": [f"tcp://127.0.0.1:{lap_sync}"],
                    })
                    pc_api.call("PUT", "/rest/config", pc_conf)
                    wait_until(has_pc)

                    # 2. 停止 pc 并手动撤除配对，验证 SIGUSR1 立即唤醒阻塞 select 重新配对
                    pc_proc.kill()
                    pc_proc.wait(timeout=5)
                    lap_conf = lap_api.call("GET", "/rest/config")
                    lap_conf["devices"] = [d for d in lap_conf["devices"] if d["deviceID"] != pc_id]
                    lap_api.call("PUT", "/rest/config", lap_conf)
                    assert not has_pc()
                    before = state["configures"]
                    os.kill(os.getpid(), signal.SIGUSR1)
                    wait_until(lambda: state["configures"] > before and has_pc())

                    state["stop"] = True
                    os.kill(os.getpid(), signal.SIGUSR1)
                except BaseException as exc:
                    state["err"] = exc
                    state["stop"] = True
                    os.kill(os.getpid(), signal.SIGUSR1)

            t = threading.Thread(target=driver, daemon=True)
            with patch.dict(os.environ, {"STGUIADDRESS": f"http://127.0.0.1:{lap_gui}"}), \
                 patch.object(easync, "fetch_cert", side_effect=fake_fetch), \
                 patch.object(easync, "configure", side_effect=wrapped_configure), \
                 patch.object(easync.SyncthingAPI, "open_get", wrapped_open_get):
                t.start()
                try:
                    easync.watch(lap, cfg, delays=())
                except _StopWatch:
                    pass
                t.join(timeout=5)
            if state["err"] is not None:
                raise state["err"]
        finally:
            for p in (lap_proc, pc_proc):
                if p.poll() is None:
                    p.terminate()
                    p.wait(timeout=15)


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

        (world / "level.dat").write_text("v2")
        run(home, "push")
        write_cfg(home, host="lap", keep=1)
        shutil.rmtree(world)
        run(home, "pull")
        assert archive.exists() and (world / "level.dat").read_text() == "v2"

        (store / f"{state.read_text()}.json").unlink()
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

        lock = w_lap / "session.lock"
        assert "拒绝删除忽略项" in run(lap, "pull", "minecraft", stdin="discard\n", fail=True)
        assert lock.read_text() == "active-lock"
        assert (w_lap / "level.dat").read_text() == "v1-accidental"
        lock.rename(lap / "session.lock")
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

        real_run = subprocess.run
        for name in ("level.dat", "session.lock"):
            def write_before_exchange(*a, **kw):
                (w_lap / name).write_text("late")
                return real_run(*a, **kw)

            with patch.object(subprocess, "run", write_before_exchange), TestCase().assertRaises(ValueError) as err:
                easync.run_zstd_op(args, lap, cfg, "minecraft", share)
            old, = w_lap.parent.glob(".easync-*")
            assert str(old) in str(err.exception) and (old / name).read_text() == "late"
            assert (w_lap / "level.dat").read_text() == "gc-4"
            shutil.rmtree(w_lap)
            old.rename(w_lap)

        (w_lap / "evil").symlink_to("/etc/passwd")
        run(lap, "push", "minecraft", fail=True)


def test_three_hosts_different_paths():
    paths = {
        "pc": "Game/Mite/saves/float copy",
        "lap": "Games/saves/my-world",
        "hjl": ".minecraft/saves/world",
    }
    ips = {"pc": "127.0.0.1", "lap": "127.0.0.2", "hjl": "127.0.0.3"}

    def wait_until(pred, timeout=15.0):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if pred():
                return
            time.sleep(0.1)
        raise AssertionError("timed out waiting for sync")

    with TemporaryDirectory() as tmp:
        homes = {name: Path(tmp) / name for name in paths}
        sync_ports = {name: free_port(ips[name]) for name in paths}
        gui_ports = {name: free_port() for name in paths}
        procs = []
        try:
            for name, home in homes.items():
                home.mkdir()
                stub_et(home, ok=True)
                st_dir = home / ".local/state/syncthing"
                generate_device(st_dir, listen_port=sync_ports[name], listen_ip=ips[name])
                peers = {other: f"{ips[other]}:{sync_ports[other]}" for other in paths if other != name}
                write_cfg(home, host=name, peers=peers, shares={
                    "minecraft": {
                        "mode": "direct",
                        "path": paths[name],
                        "hosts": list(paths),
                        "ignorePatterns": ["session.lock"],
                        "keep": 3,
                    }
                })
                procs.append(subprocess.Popen(
                    ["syncthing", "serve", f"--home={st_dir}", "--no-browser",
                     f"--gui-address=127.0.0.1:{gui_ports[name]}"],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    env={**os.environ, "PATH": TOOL_PATH},
                ))

            apis = {}
            for name, home in homes.items():
                api = easync.SyncthingAPI(home, retries=40)
                api.gui_addr = f"http://127.0.0.1:{gui_ports[name]}"
                api.call("GET", "/rest/system/status")
                apis[name] = api

            pc_world = homes["pc"] / paths["pc"]
            pc_world.mkdir(parents=True)
            (pc_world / "level.dat").write_text("seed-123")
            (pc_world / "session.lock").write_text("lock")

            for name, home in homes.items():
                run(home, "_configure", extra_env={"STGUIADDRESS": f"http://127.0.0.1:{gui_ports[name]}"})

            lap_world = homes["lap"] / paths["lap"]
            hjl_world = homes["hjl"] / paths["hjl"]
            wait_until(lambda: (
                (lap_world / "level.dat").is_file()
                and (lap_world / "level.dat").read_text() == "seed-123"
                and (hjl_world / "level.dat").is_file()
                and (hjl_world / "level.dat").read_text() == "seed-123"
                and not (lap_world / "session.lock").exists()
                and not (hjl_world / "session.lock").exists()
            ))

            (hjl_world / "player.dat").write_text("hjl-pos")
            apis["hjl"].call("POST", "/rest/db/scan?folder=minecraft")
            wait_until(lambda: (
                (pc_world / "player.dat").is_file()
                and (pc_world / "player.dat").read_text() == "hjl-pos"
                and (lap_world / "player.dat").is_file()
                and (lap_world / "player.dat").read_text() == "hjl-pos"
            ))
            lap_env = {"STGUIADDRESS": f"http://127.0.0.1:{gui_ports['lap']}"}
            wait_until(lambda: "sync " in run(homes["lap"], extra_env=lap_env))
        finally:
            for p in procs:
                if p.poll() is None:
                    p.terminate()
                    p.wait(timeout=15)

        for name, home in homes.items():
            cfg = json.loads((home / "easync.json").read_text())
            cfg["shares"]["minecraft"]["mode"] = "zstd"
            (home / "easync.json").write_text(json.dumps(cfg))

        (pc_world / "level.dat").write_text("zstd-v2")
        run(homes["pc"], "push", "minecraft")
        sync_stores(homes["pc"], homes["lap"])
        sync_stores(homes["pc"], homes["hjl"])
        run(homes["lap"], "pull", "minecraft", "--discard-local")
        run(homes["hjl"], "pull", "minecraft", "--discard-local")
        assert (lap_world / "level.dat").read_text() == "zstd-v2"
        assert (hjl_world / "level.dat").read_text() == "zstd-v2"


def test_reset_recovers_marker_and_resyncs():
    def wait_until(pred, timeout=20.0):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if pred():
                return
            time.sleep(0.1)
        raise AssertionError("timed out waiting for sync")

    with TemporaryDirectory() as tmp:
        hosts = ("pc", "lap")
        ips = {"pc": "127.0.0.1", "lap": "127.0.0.2"}
        homes = {name: Path(tmp) / name for name in hosts}
        sync_ports = {name: free_port(ips[name]) for name in hosts}
        gui_ports = {name: free_port() for name in hosts}
        envs = {name: {"STGUIADDRESS": f"http://127.0.0.1:{gui_ports[name]}"} for name in hosts}
        procs = []
        try:
            for name, home in homes.items():
                home.mkdir()
                stub_et(home, ok=True)
                st_dir = home / ".local/state/syncthing"
                generate_device(st_dir, listen_port=sync_ports[name], listen_ip=ips[name])
                other = "lap" if name == "pc" else "pc"
                write_cfg(home, host=name, peers={other: f"{ips[other]}:{sync_ports[other]}"}, shares={
                    "minecraft": {
                        "mode": "direct",
                        "path": "world",
                        "hosts": list(hosts),
                        "ignorePatterns": ["session.lock"],
                        "keep": 3,
                    }
                })
                procs.append(subprocess.Popen(
                    ["syncthing", "serve", f"--home={st_dir}", "--no-browser",
                     f"--gui-address=127.0.0.1:{gui_ports[name]}"],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    env={**os.environ, "PATH": TOOL_PATH},
                ))

            for name, home in homes.items():
                api = easync.SyncthingAPI(home, retries=40)
                api.gui_addr = envs[name]["STGUIADDRESS"]
                api.call("GET", "/rest/system/status")

            pc_world = homes["pc"] / "world"
            lap_world = homes["lap"] / "world"
            pc_world.mkdir(parents=True)
            (pc_world / "level.dat").write_text("seed-pc")
            (pc_world / "region.mca").write_text("chunks-pc")

            for name, home in homes.items():
                run(home, "_configure", extra_env=envs[name])

            wait_until(lambda: (
                (lap_world / "level.dat").is_file()
                and (lap_world / "region.mca").is_file()
                and "Up to Date" in run(homes["lap"], extra_env=envs["lap"])
            ))

            # 1. 误删目录后解压备份但缺失 .stfolder -> ERROR -> eznc reset minecraft 恢复且备份文件完好
            shutil.rmtree(lap_world)
            lap_world.mkdir()
            (lap_world / "backup.dat").write_text("restored-backup")
            run(homes["lap"], "_configure", extra_env=envs["lap"])
            assert not (lap_world / ".stfolder").exists()
            with patch.dict(os.environ, envs["lap"]):
                easync.try_rescan(homes["lap"], "minecraft")
            wait_until(lambda: "ERROR" in run(homes["lap"], extra_env=envs["lap"]))

            reset_out = run(homes["lap"], "reset", "minecraft", extra_env=envs["lap"])
            assert "已重置: minecraft" in reset_out
            assert (lap_world / ".stfolder").is_dir()
            assert (lap_world / ".stignore").read_text() == "session.lock\n"
            assert (lap_world / "backup.dat").read_text() == "restored-backup"
            wait_until(lambda: (
                "ERROR" not in (out := run(homes["lap"], extra_env=envs["lap"]))
                and "Up to Date" in out
                and (pc_world / "backup.dat").is_file()
                and (pc_world / "backup.dat").read_text() == "restored-backup"
            ))

            # 2. 误删整个目录和主动暂停后移走旧副本，都可以重新拉取。
            lap_api = easync.SyncthingAPI(homes["lap"])
            lap_api.gui_addr = envs["lap"]["STGUIADDRESS"]
            folder_url = "/rest/config/folders/minecraft"
            for paused in (False, True):
                if paused:
                    run(homes["lap"], "pause", "minecraft", extra_env=envs["lap"])
                    assert lap_api.call("GET", folder_url)["paused"]
                    lap_world.rename(homes["lap"] / "old-world")
                else:
                    shutil.rmtree(lap_world)
                reset_out = run(homes["lap"], "reset", "minecraft", extra_env=envs["lap"])
                assert "已重置: minecraft" in reset_out
                assert lap_api.call("GET", folder_url)["paused"] == paused
                if paused:
                    run(homes["lap"], "resume", "minecraft", extra_env=envs["lap"])
                    assert not lap_api.call("GET", folder_url)["paused"]
                wait_until(lambda: (
                    (lap_world / "level.dat").is_file()
                    and (lap_world / "level.dat").read_text() == "seed-pc"
                    and (lap_world / "region.mca").is_file()
                    and (lap_world / "region.mca").read_text() == "chunks-pc"
                    and (lap_world / "backup.dat").is_file()
                    and (lap_world / "backup.dat").read_text() == "restored-backup"
                ))
            assert (pc_world / "level.dat").read_text() == "seed-pc"
            assert (pc_world / "region.mca").read_text() == "chunks-pc"
            assert (pc_world / "backup.dat").read_text() == "restored-backup"

            # 在收到远端覆盖和删除的一侧恢复历史。
            pc_api = easync.SyncthingAPI(homes["pc"])
            pc_api.gui_addr = envs["pc"]["STGUIADDRESS"]
            (pc_world / "level.dat").write_text("new-level")
            (pc_world / "region.mca").unlink()
            pc_api.call("POST", "/rest/db/scan?folder=minecraft")
            history = "/rest/folder/versions?folder=minecraft"
            wait_until(lambda: {"level.dat", "region.mca"} <= lap_api.call("GET", history).keys())
            env = envs["lap"]
            assert (lap_world / "level.dat").read_text() == "new-level"
            assert not (lap_world / "region.mca").exists()
            run(homes["lap"], "restore", "minecraft", stdin="n\n", fail=True, extra_env=env)
            assert not (lap_world / "region.mca").exists()
            run(homes["lap"], "restore", "minecraft", stdin="restore\n", extra_env=env)
            assert (lap_world / "region.mca").read_text() == "chunks-pc"
            assert (lap_world / "level.dat").read_text() == "new-level"
            run(homes["lap"], "restore", "minecraft", "level.dat", stdin="1\nrestore\n", extra_env=env)
            assert (lap_world / "level.dat").read_text() == "seed-pc"
            wait_until(lambda: (pc_world / "region.mca").is_file() and (pc_world / "level.dat").read_text() == "seed-pc")
            assert (pc_world / "region.mca").read_text() == "chunks-pc"
            assert not list(pc_world.glob("*.sync-conflict-*"))
            run(homes["lap"], "reset", "missing", fail=True, extra_env=envs["lap"])
        finally:
            for p in procs:
                if p.poll() is None:
                    p.terminate()
                    p.wait(timeout=15)


if __name__ == "__main__":
    test_standby_status()
    test_local_pairing()
    test_reconcile_and_reset()
    test_direct_recovery_guards()
    test_status_is_read_only()
    test_watch_retries_unpaired_peers()
    test_archive_repair_and_retention()
    test_zstd_handoff_fork_rollback_guards()
    test_live_status()
    test_live_watch_events_and_sigusr1()
    test_three_hosts_different_paths()
    test_reset_recovers_marker_and_resyncs()
    print("test_easync.py OK")
