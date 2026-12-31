import argparse
import base64
import concurrent.futures
import fcntl
import fnmatch
import hashlib
import http.client
import ipaddress
import json
import os
import re
import select
import shutil
import signal
import ssl
import stat
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import urllib.parse
import xml.etree.ElementTree as ET
from contextlib import contextmanager
from datetime import datetime
from pathlib import Path

HASH = re.compile(r"[0-9a-f]{64}")
AUTO_IGNORE = {".stfolder", ".stversions"}


# --- 基础工具 ---

def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def quote(s):
    return urllib.parse.quote(s, safe="")


def fmt_bytes(n):
    if n >= 1048576:
        return f"{n / 1048576:.1f} MiB"
    return f"{n / 1024:.1f} KiB" if n >= 1024 else f"{n} B"


def fmt_time(ts):
    if not ts or ts.startswith("0001-"):
        return ""
    return datetime.fromisoformat(ts).astimezone().strftime("%m-%d %H:%M")


def print_rows(rows, indent=""):
    if not rows:
        return
    widths = [max(len(r[i]) for r in rows) for i in range(len(rows[0]) - 1)]
    for row in rows:
        head = "  ".join(f"{c:<{w}}" for c, w in zip(row, widths))
        print(f"{indent}{head}  {row[-1]}".rstrip())


def sha256_file(path):
    require(stat.S_ISREG(path.lstat().st_mode), f"非普通文件: {path}")
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


# --- Syncthing API、自动配对与事件监听 ---

class _UnbufferedResponse(http.client.HTTPResponse):
    def __init__(self, sock, *args, **kwargs):
        super().__init__(sock, *args, **kwargs)
        self.fp.close()
        self.fp = sock.makefile("rb", buffering=0)


class SyncthingAPI:
    def __init__(self, home, *, retries=1):
        self.conf_dir = Path(os.environ.get("STCONFDIR") or (home / ".local/state/syncthing"))
        self.gui_addr = os.environ.get("STGUIADDRESS", "http://127.0.0.1:8384")
        self.retries = retries
        self.api_key = None

    def _load_key(self):
        xml_file = self.conf_dir / "config.xml"
        require(xml_file.is_file(), f"服务未运行 ({xml_file} 不存在)")
        elem = ET.parse(xml_file).find("./gui/apikey")
        require(elem is not None and elem.text, f"无法读取 API Key ({xml_file})")
        self.api_key = elem.text
        return self.api_key

    def _endpoint(self):
        u = urllib.parse.urlsplit(self.gui_addr)
        require(u.scheme == "http" and u.hostname in ("localhost", "127.0.0.1", "::1"),
                "Syncthing API 仅允许本机地址")
        return u.hostname, u.port or 8384, u.path.rstrip("/")

    def open_get(self, path, timeout=5):
        host, port, base = self._endpoint()
        conn = http.client.HTTPConnection(host, port, timeout=timeout)
        conn.response_class = _UnbufferedResponse
        try:
            conn.request("GET", base + path, headers={"X-API-Key": self.api_key or self._load_key()})
            return conn
        except Exception:
            conn.close()
            raise

    def call(self, method, path, payload=None, timeout=5):
        host, port, base = self._endpoint()
        body = json.dumps(payload).encode() if payload is not None else None
        for attempt in range(self.retries):
            try:
                key = self.api_key or self._load_key()
                conn = http.client.HTTPConnection(host, port, timeout=timeout)
                try:
                    conn.request(method, base + path, body=body,
                                 headers={"X-API-Key": key, "Content-Type": "application/json"})
                    resp = conn.getresponse()
                    raw = resp.read()
                finally:
                    conn.close()
                require(200 <= resp.status < 300, f"Syncthing HTTP {resp.status}: {path}")
                return json.loads(raw) if raw else None
            except (OSError, http.client.HTTPException, ET.ParseError, json.JSONDecodeError, ValueError):
                if attempt + 1 >= self.retries:
                    raise
                self.api_key = None
                time.sleep(0.25)


def extract_ip(addr):
    return (addr.rsplit(":", 1)[0] if ":" in addr else addr).strip("[]")


def split_peer(addr):
    ip, _, port = addr.partition(":")
    return str(ipaddress.IPv4Address(ip)), int(port or 22000)


def fetch_cert(addr, timeout=2):
    return ssl.get_server_certificate(split_peer(addr), timeout=timeout)


def discover_id(api, addr, timeout=2, *, pem=None):
    pem = pem or fetch_cert(addr, timeout=timeout)
    raw = base64.b32encode(hashlib.sha256(ssl.PEM_cert_to_DER_cert(pem)).digest()).decode().rstrip("=")
    res = api.call("GET", f"/rest/svc/deviceid?id={raw}")
    require(res and res.get("id"), "无法确认远端设备 ID")
    return res["id"]


def discover_peers(api, peers_to_probe, timeout=2):
    if not peers_to_probe:
        return {}
    pems = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(len(peers_to_probe), 8)) as pool:
        futs = {pool.submit(fetch_cert, ip, timeout): (host, ip) for host, ip in peers_to_probe.items()}
        for fut, (host, ip) in futs.items():
            try:
                pems[host] = (ip, fut.result())
            except (OSError, ValueError):
                pass
    found = {}
    for host, (ip, pem) in pems.items():
        try:
            found[host] = discover_id(api, ip, timeout=timeout, pem=pem)
        except (OSError, http.client.HTTPException, ET.ParseError, json.JSONDecodeError, ValueError):
            pass
    return found


def write_stignore(folder_path, patterns):
    folder_path.mkdir(parents=True, exist_ok=True)
    text = "\n".join(patterns) + ("\n" if patterns else "")
    ig = folder_path / ".stignore"
    if ig.is_file() and ig.read_text() == text:
        return
    tmp = folder_path / ".syncthing.stignore.tmp"
    tmp.write_text(text)
    tmp.replace(ig)


@contextmanager
def pair_lock(home):
    lock_dir = home / ".local/state/easync"
    lock_dir.mkdir(parents=True, exist_ok=True)
    with (lock_dir / ".pair.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield lock_dir


def configure(api, home, cfg, my_id, discovered=None, *, reset=()):
    with pair_lock(home) as lock_dir:
        conf = api.call("GET", "/rest/config")
        orig_devices = conf.get("devices") or []
        orig_folders = conf.get("folders") or []

        by_id = {d["deviceID"]: d for d in orig_devices}
        by_name = {}
        for d in orig_devices:
            if d["deviceID"] != my_id and not d.get("introducedBy") and d.get("name") in cfg["peers"]:
                by_name.setdefault(d["name"], d)

        full_reconcile = discovered is None
        if full_reconcile:
            try:
                conns = (api.call("GET", "/rest/system/connections") or {}).get("connections", {})
            except (OSError, http.client.HTTPException, ET.ParseError, json.JSONDecodeError, ValueError):
                conns = {}
            to_probe = {
                h: ip for h, ip in cfg["peers"].items()
                if h not in by_name or not conns.get(by_name[h]["deviceID"], {}).get("connected")
            }
            discovered = discover_peers(api, to_probe)

        devices = {my_id: by_id[my_id]} if my_id in by_id else {}
        paired = {}
        for host, peer_addr in cfg["peers"].items():
            live_id = discovered.get(host)
            if live_id and live_id != my_id:
                dev = dict(by_id[live_id]) if live_id in by_id else {"deviceID": live_id}
                key = live_id
            elif host in by_name:
                dev = dict(by_name[host])
                key = dev["deviceID"]
            else:
                continue
            require(key not in devices, f"设备 ID 冲突: {host} ({key})")
            if dev.get("introducedBy"):
                del dev["introducedBy"]
            if by_name.get(host, {}).get("paused"):
                dev["paused"] = True
            ip, port = split_peer(peer_addr)
            dev.update(name=host, addresses=[f"tcp://{ip}:{port}"], introducer=False,
                       autoAcceptFolders=False, allowedNetworks=[f"{ip}/32"])
            paired[host] = key
            devices[key] = dev

        managed_file = lock_dir / "managed-folders"
        previous = set(managed_file.read_text().splitlines()) if managed_file.exists() else set()
        managed = {f for s in cfg["managed"] for f in (s, f"easync-{s}")}
        current = set()
        initialize = {}
        existing = {f["id"]: f for f in orig_folders}
        folders = {fid: f for fid, f in existing.items() if fid not in managed and fid not in previous}
        for sid, s in cfg["shares"].items():
            archive = s["mode"] == "zstd"
            fid = f"easync-{sid}" if archive else sid
            current.add(fid)
            folder = dict(existing.get(fid, {"id": fid, "label": fid}))
            versioning = dict(folder.get("versioning") or {})
            versioning["type"] = "" if archive else "staggered"
            if not archive:
                versioning["params"] = {"cleanInterval": "3600", "maxAge": "2592000"}
            folder_path = home / (f".local/share/easync/{sid}" if archive else s["path"])
            folder.update(path=str(folder_path), type="sendreceive", fsWatcherDelayS=5 if archive else 30,
                          versioning=versioning)
            if sid in reset or fid not in existing:
                folder_path.mkdir(parents=True, exist_ok=True)
                require(os.access(folder_path, os.W_OK | os.X_OK), f"无法写入同步目录: {folder_path}")
                initialize[fid] = folder_path, None if archive else s["ignorePatterns"]
            elif full_reconcile and not archive and not folder.get("paused") and (folder_path / ".stfolder").is_dir():
                write_stignore(folder_path, s["ignorePatterns"])
            members = {m["deviceID"]: m for m in folder.get("devices") or []}
            allowed = {my_id: members.get(my_id, {"deviceID": my_id})}
            for name in s["hosts"]:
                if key := paired.get(name):
                    member = dict(members.get(key, {"deviceID": key}))
                    if member.get("introducedBy"):
                        del member["introducedBy"]
                    allowed[key] = member
            if allowed != members:
                folder["devices"] = list(allowed.values())
            folders[fid] = folder

        if reset:
            # 先移除旧索引再补标记，避免把清空的目录当作本机删除。
            remaining = [f for f in orig_folders if f["id"] not in initialize]
            if len(remaining) != len(orig_folders):
                api.call("PUT", "/rest/config", {**conf, "folders": remaining})
        for path, patterns in initialize.values():
            if patterns is not None:
                write_stignore(path, patterns)
            (path / ".stfolder").mkdir(exist_ok=True)
        if reset or devices != by_id or folders != existing:
            conf.update(devices=list(devices.values()), folders=list(folders.values()))
            api.call("PUT", "/rest/config", conf)
        if current != previous:
            tmp = lock_dir / ".managed-folders.tmp"
            tmp.write_text("\n".join(sorted(current)))
            tmp.replace(managed_file)
        return paired


def cmd_reset(args, home, cfg):
    targets = [args.id] if args.id else list(cfg["shares"])
    api = SyncthingAPI(home, retries=5)
    my_id = api.call("GET", "/rest/system/status")["myID"]
    configure(api, home, cfg, my_id, reset=targets)
    print(f"已重置: {', '.join(targets)}")
    return 0


def set_paused(api, home, ident, share, paused):
    fid = f"easync-{ident}" if share["mode"] == "zstd" else ident
    url = f"/rest/config/folders/{quote(fid)}"
    with pair_lock(home):
        api.call("PATCH", url, {"paused": paused})
        require(api.call("GET", url)["paused"] == paused, f"未能确认共享状态: {ident}")
    print(f"{ident}: {'已暂停' if paused else '已恢复同步'}")


def restore_versions(api, home, ident, share, filename):
    root = home / share["path"]
    url = f"/rest/folder/versions?folder={quote(ident)}"

    def check_folder():
        folder = api.call("GET", f"/rest/config/folders/{quote(ident)}")
        require(Path(folder["path"]) == root and root.is_dir() and not root.is_symlink(),
                f"共享路径不一致、缺失或为软链: {root}")
        require(not folder["paused"] and (root / ".stfolder").is_dir(), "请先恢复共享或修复目录标记")

    def local_file(name):
        path = root / name
        require(path.resolve() == root.resolve() / name and not path.is_symlink(), f"拒绝软链: {name!r}")
        try:
            st = path.stat()
        except FileNotFoundError:
            return None
        require(stat.S_ISREG(st.st_mode), f"恢复目标不是普通文件: {name!r}")
        return st.st_ino, st.st_size, st.st_mtime_ns

    check_folder()
    history = api.call("GET", url, timeout=60) or {}
    selected, before = {}, {}
    for name, versions in sorted(history.items()):
        if filename is not None and name != filename:
            continue
        require(all(p not in ("", ".", "..") for p in name.split("/")), f"非法历史路径: {name!r}")
        if not versions or name == ".stignore" or is_ignored(name, share["ignorePatterns"]):
            continue
        current = local_file(name)
        if filename is None and current is not None:
            continue
        versions = sorted(versions, key=lambda v: datetime.fromisoformat(v["versionTime"]), reverse=True)
        index = 1
        if filename is not None:
            for i, v in enumerate(versions, 1):
                print(f"[{i}] {v['versionTime']}  {fmt_bytes(v['size'])}")
            choice = input("选择历史版本序号（回车取消）: ").strip()
            require(choice.isdecimal() and 1 <= int(choice) <= len(versions), "未选择有效版本，已取消")
            index = int(choice)
        selected[name] = versions[index - 1]["versionTime"]
        before[name] = current
        print(f"{'覆盖' if current else '补回'} {name!r}  {selected[name]}")

    require(selected, "没有匹配的可恢复文件。请在接收删除的主机尝试，或指定要回滚的相对文件路径")
    print(f"将恢复 {len(selected)} 个文件并同步到对端。逐文件历史可能来自不同时间，请先关闭应用。")
    require(input("输入 restore 继续: ").strip() == "restore", "已取消")
    # Syncthing 先归档当前文件，避免同秒的归档名覆盖待恢复版本。
    if filename and before[filename] is not None:
        now = time.time()
        if any(int(datetime.fromisoformat(v["versionTime"]).timestamp()) == int(now) for v in history[filename]):
            time.sleep(int(now) + 1 - now)
    with pair_lock(home):
        check_folder()
        require(all(local_file(name) == before[name] for name in selected), "确认期间本地文件发生变化，已中止")
        try:
            errors = api.call("POST", url, selected, timeout=120) or {}
        except (OSError, http.client.HTTPException, ValueError) as exc:
            raise ValueError(f"恢复结果未确认，请先核对本机文件再重试: {exc}") from exc
        # 重建索引后，归档的旧修改时间可能让对端的删除记录胜出。
        for name in selected.keys() - errors.keys():
            os.utime(root / name, follow_symlinks=False)
        if errors:
            raise ValueError("部分文件可能已恢复，请核对结果。失败项:\n" +
                             "\n".join(f"{name!r}: {err}" for name, err in errors.items()))
        try_rescan(home, ident)
    print(f"已恢复 {len(selected)} 个文件")


def watch(home, cfg, *, delays=(3, 9)):
    if not cfg["shares"] or not cfg["peers"]:
        return 0
    r_fd, w_fd = os.pipe()
    os.set_blocking(r_fd, False)
    os.set_blocking(w_fd, False)
    prev = {}

    def wake(_sig, _frame):
        try:
            os.write(w_fd, b"\x01")
        except OSError:
            pass

    def drain():
        try:
            while os.read(r_fd, 4096):
                pass
        except BlockingIOError:
            pass

    def pair_peers(peers):
        nonlocal paired
        if found := discover_peers(api, peers):
            paired = configure(api, home, cfg, my_id, discovered=found)

    def pair_addrs(addrs):
        ips = {extract_ip(a) for a in addrs if a}
        if ips:
            pair_peers({h: addr for h, addr in cfg["peers"].items() if split_peer(addr)[0] in ips})

    def probe_burst():
        for idx, delay in enumerate((0, *delays)):
            if idx:
                if select.select([r_fd], [], [], delay)[0]:
                    drain()
            api = SyncthingAPI(home, retries=40)
            my_id = api.call("GET", "/rest/system/status")["myID"]
            paired = configure(api, home, cfg, my_id)
            conns = (api.call("GET", "/rest/system/connections") or {}).get("connections", {})
            if all((did := paired.get(h)) and conns.get(did, {}).get("connected") for h in cfg["peers"]):
                break
        return api, my_id, paired

    if threading.current_thread() is threading.main_thread():
        prev = {sig: signal.signal(sig, wake) for sig in (signal.SIGUSR1, signal.SIGHUP)}

    events_filter = "PendingDevicesChanged,DeviceRejected"
    try:
        while True:
            try:
                api, my_id, paired = probe_burst()
                events = api.call("GET", f"/rest/events?limit=1&events={events_filter}&timeout=0") or []
                last_id = events[-1]["id"] if events else 0
                pending = api.call("GET", "/rest/cluster/pending/devices") or {}
                pair_addrs(v.get("address") for v in pending.values() if isinstance(v, dict))

                retry = 30
                retry_at = time.monotonic() + retry
                while True:
                    missing = {h: addr for h, addr in cfg["peers"].items() if h not in paired}
                    wait = retry_at - time.monotonic() if missing else 3610
                    if wait <= 0:
                        pair_peers(missing)
                        retry = min(300, retry * 2)
                        retry_at = time.monotonic() + retry
                        continue
                    conn = api.open_get(f"/rest/events?since={last_id}&events={events_filter}&timeout=3600", timeout=3610)
                    resp = None
                    try:
                        resp = conn.getresponse()
                        require(200 <= resp.status < 300, f"Syncthing HTTP {resp.status}: /rest/events")
                        readable, _, _ = select.select([conn.sock, r_fd], [], [], wait)
                        if r_fd in readable:
                            drain()
                            break
                        if conn.sock not in readable:
                            continue
                        raw = resp.read()
                    finally:
                        if resp is not None:
                            resp.close()
                        conn.close()
                    if evs := (json.loads(raw) if raw else []):
                        last_id = evs[-1]["id"]
                        addrs = []
                        for ev in evs:
                            data = ev.get("data") or {}
                            addrs.append(data.get("address"))
                            addrs.extend((x or {}).get("address") for x in data.get("added") or [])
                        pair_addrs(addrs)
            except (OSError, http.client.HTTPException, ET.ParseError, json.JSONDecodeError, ValueError):
                time.sleep(1)
    finally:
        for sig, handler in prev.items():
            signal.signal(sig, handler)
        os.close(r_fd)
        os.close(w_fd)


def try_rescan(home, folder_id):
    try:
        SyncthingAPI(home).call("POST", f"/rest/db/scan?folder={quote(folder_id)}", timeout=3)
    except Exception:
        pass


# --- 目录扫描与 zstd 归档 ---

def is_ignored(rel_posix, patterns):
    parts = rel_posix.split("/")
    if any(p in AUTO_IGNORE or p.startswith((".syncthing.", "~syncthing~")) for p in parts):
        return True
    for pat in patterns:
        if "/" in pat:
            if fnmatch.fnmatchcase(rel_posix, pat.lstrip("/")):
                return True
        elif any(fnmatch.fnmatchcase(p, pat) for p in parts):
            return True
    return False


def scan_tree(root, patterns, *, replacing=False):
    if not root.exists() and not root.is_symlink():
        return None, []
    require(root.is_dir(), f"目标不是目录: {root}")
    manifest, entries = {}, []

    def walk(cur):
        for p in sorted(cur.iterdir(), key=lambda x: x.name):
            rel = p.relative_to(root).as_posix()
            mode = p.lstat().st_mode
            if is_ignored(rel, patterns):
                if replacing:
                    if p.name == ".stfolder":
                        continue
                    if p.name == ".stversions" and stat.S_ISDIR(mode) and not any(p.iterdir()):
                        continue
                    raise ValueError(f"拒绝删除忽略项，请先移出目录: {p}")
                continue
            if stat.S_ISDIR(mode):
                manifest[rel] = None
                entries.append((rel, True))
                walk(p)
            elif stat.S_ISREG(mode):
                manifest[rel] = sha256_file(p)
                entries.append((rel, False))
            else:
                raise ValueError(f"拒绝目录内软链或特殊文件: {p}")

    walk(root)
    return hashlib.sha256(json.dumps(manifest, sort_keys=True).encode()).hexdigest(), entries


def pack_zstd(root, entries, dst):
    with tarfile.open(dst, "w:zst") as tf:
        for rel, is_dir in entries:
            src = root / rel
            st = src.lstat()
            ti = tarfile.TarInfo(rel)
            ti.mtime = int(st.st_mtime)
            if is_dir:
                ti.type = tarfile.DIRTYPE
                ti.mode = 0o755
                tf.addfile(ti)
            else:
                require(stat.S_ISREG(st.st_mode), f"非普通文件: {src}")
                ti.size = st.st_size
                ti.mode = 0o755 if (st.st_mode & 0o111) else 0o644
                with src.open("rb") as f:
                    tf.addfile(ti, f)


def install_zstd(archive, expected_tree, target, patterns, live_tree):
    if live_tree is None:
        require(not os.path.lexists(target), f"目标已存在: {target}")
    real_target = target.resolve() if live_tree is not None and target.is_symlink() else target
    real_target.parent.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=".easync-", dir=real_target.parent))
    stage_stat = stage.lstat()
    try:
        def check_member(member, dest):
            member = tarfile.data_filter(member, dest)
            require(not is_ignored(Path(member.name).as_posix(), patterns), f"快照含忽略项: {member.name}")
            return member

        with tarfile.open(archive, "r:zst") as tf:
            tf.extractall(stage, filter=check_member)
        require(scan_tree(stage, patterns)[0] == expected_tree, f"快照解压校验失败: {archive.name}")
        require(scan_tree(target, patterns, replacing=True)[0] == live_tree, "解压期间本地目录发生变化，已中止")
        flag = "--update=none-fail" if live_tree is None else "--exchange"
        subprocess.run(["mv", "-T", "--no-copy", flag, str(stage), str(real_target)], check=True)
    finally:
        # 即使 mv 被中断，也要区分解压目录和已换出的旧目录。
        if live_tree is not None and not os.path.samestat(stage_stat, stage.lstat()):
            try:
                require(scan_tree(stage, patterns, replacing=True)[0] == live_tree, "交换期间本地目录发生变化")
            except (OSError, ValueError) as exc:
                raise ValueError(f"快照已安装，旧目录保留在 {stage}：{exc}") from exc
        shutil.rmtree(stage, ignore_errors=True)


# --- 快照历史与回收 ---

def archive_ok(store, archive_hash):
    zst = store / f"{archive_hash}.tar.zst"
    return zst.is_file() and sha256_file(zst) == archive_hash


def load_history(store, saved=None):
    records = {}
    if store.exists():
        for p in store.iterdir():
            if p.suffix != ".json" or not HASH.fullmatch(p.stem):
                continue
            raw = p.read_bytes()
            require(hashlib.sha256(raw).hexdigest() == p.stem, f"快照元数据损坏: {p}")
            rec = json.loads(raw)
            require(
                isinstance(rec, dict)
                and HASH.fullmatch(rec.get("archive", ""))
                and HASH.fullmatch(rec.get("tree", ""))
                and isinstance(rec.get("parents"), list)
                and all(isinstance(x, str) and HASH.fullmatch(x) for x in rec["parents"])
                and isinstance(rec.get("host"), str) and rec["host"]
                and datetime.fromisoformat(rec["time"]),
                f"非法快照元数据: {p}",
            )
            records[p.stem] = rec
    require(saved is None or saved in records, f"本机版本 {saved} 的清单缺失，请先恢复清单或等待同步")
    all_parents = {x for r in records.values() for x in r["parents"]}
    require(all_parents <= records.keys(), "快照元数据正在同步中，请稍候重试")
    heads = sorted(records.keys() - all_parents, key=lambda k: (records[k]["time"], k), reverse=True)
    return records, heads


def publish_record(store, host, parents, archive_hash, tree_hash):
    rec = {
        "archive": archive_hash,
        "host": host,
        "parents": sorted(set(parents)),
        "time": datetime.now().astimezone().isoformat(timespec="seconds"),
        "tree": tree_hash,
    }
    raw = json.dumps(rec, sort_keys=True).encode()
    key = hashlib.sha256(raw).hexdigest()
    dst = store / f"{key}.json"
    if not dst.exists():
        with tempfile.TemporaryDirectory(dir=store.parent) as tmp:
            staged = Path(tmp) / dst.name
            staged.write_bytes(raw)
            staged.replace(dst)
    return key


def prune_archives(store, records, heads, saved, keep):
    keep_blobs = {records[k]["archive"] for k in heads}
    if saved in records:
        keep_blobs.add(records[saved]["archive"])
    children = dict.fromkeys(records, 0)
    for rec in records.values():
        for parent in rec["parents"]:
            children[parent] += 1
    frontier, recent = set(heads), set()
    while frontier and len(recent) < keep:
        key = max(frontier, key=lambda k: (records[k]["time"], k))
        frontier.remove(key)
        recent.add(records[key]["archive"])
        for parent in records[key]["parents"]:
            children[parent] -= 1
            if not children[parent]:
                frontier.add(parent)
    expired = {rec["archive"] for rec in records.values()} - keep_blobs - recent
    for archive in store.glob("*.tar.zst"):
        if archive.name.removesuffix(".tar.zst") in expired:
            archive.unlink(missing_ok=True)


def snapshot_state(home, ident, *, allow_missing=False):
    store = home / ".local/share/easync" / ident
    state_file = home / ".local/state/easync" / f"{ident}.head"
    cur = state_file.read_text().strip() if state_file.is_file() else None
    records, heads = load_history(store, None if allow_missing else cur)
    return store, state_file, cur, records, heads


# --- 状态与快照命令 ---

def cmd_status(home, cfg):
    rc = 0
    print("[EasyTier]")
    et = subprocess.run(["easytier-cli", "peer"], capture_output=True, text=True)
    if et.returncode == 0:
        print(et.stdout.rstrip())
    else:
        print(f"未连接 ({(et.stderr or et.stdout or '未知错误').strip().splitlines()[0]})")
        rc = 1

    print("\n[Syncthing]")
    if not cfg["shares"]:
        print("未启动（本机没有启用的同步资源）")
    else:
        try:
            api = SyncthingAPI(home)
            my_id = api.call("GET", "/rest/system/status")["myID"]
            conns = api.call("GET", "/rest/system/connections").get("connections", {})
            raw_devs = [d for d in api.call("GET", "/rest/config/devices") if d["deviceID"] != my_id]
            devs = {d["deviceID"]: d.get("name") or d["deviceID"][:7] for d in raw_devs}
            by_name = {}
            for d in raw_devs:
                if d.get("name"):
                    by_name.setdefault(d["name"], d["deviceID"])
            peer_rows = []
            for host, ip in cfg["peers"].items():
                if did := by_name.get(host):
                    state = "online" if conns.get(did, {}).get("connected") else "offline"
                    peer_rows.append((host, ip, state, did[:7]))
                else:
                    peer_rows.append((host, ip, "pending", "待上线自动配对"))
            if peer_rows:
                print("Peers:")
                print_rows(peer_rows, indent="  ")
                print()

            folders = api.call("GET", "/rest/config/folders") or []
            stats = api.call("GET", "/rest/stats/folder") or {}
            print("Folders:")
            if not folders:
                print("  (无同步目录)")
            else:
                folder_rows = []
                for f in folders:
                    fid = f["id"]
                    if f.get("paused"):
                        folder_rows.append((fid, "local", "Paused"))
                        continue
                    st = api.call("GET", f"/rest/db/status?folder={quote(fid)}")
                    err = st.get("invalid") or st.get("error") or (f"pullErrors={st['pullErrors']}" if st.get("pullErrors") else "")
                    synced = fmt_time((stats.get(fid, {}).get("lastFile") or {}).get("at"))
                    if err:
                        summary = f"ERROR ({err})"
                    elif st.get("state") == "idle" and st.get("needTotalItems", 0) == 0:
                        tail = f", sync {synced}" if synced else ""
                        summary = f"Up to Date ({st.get('localFiles', 0)} files{tail})"
                    else:
                        summary = f"{st.get('state')} (need {st.get('needTotalItems', 0)} items, {fmt_bytes(st.get('needBytes', 0))})"
                    folder_rows.append((fid, "local", summary))
                    for d in f.get("devices", []):
                        did = d["deviceID"]
                        if did == my_id:
                            continue
                        comp = api.call("GET", f"/rest/db/completion?folder={quote(fid)}&device={quote(did)}")
                        state = "online" if conns.get(did, {}).get("connected") else "offline"
                        need = comp.get("needItems", 0) + comp.get("needDeletes", 0)
                        name = devs.get(did, did[:7])
                        if state == "online" and comp.get("remoteState") == "unknown":
                            detail = "syncing index (remote unknown)"
                        elif need == 0 and comp.get("needBytes", 0) == 0:
                            detail = "Up to Date (100%)"
                        else:
                            detail = f"{comp.get('completion', 0.0):.1f}% ({fmt_bytes(comp.get('needBytes', 0))}, {need} items pending)"
                        folder_rows.append((f"  {name}", state, detail))
                print_rows(folder_rows, indent="  ")
        except Exception as exc:
            print(f"状态查询失败: {exc}")
            rc = 1

    zstd_shares = {k: s for k, s in cfg["shares"].items() if s["mode"] == "zstd"}
    if zstd_shares:
        print("\n[Snapshots]")
        snap_rows = []
        for ident, s in zstd_shares.items():
            try:
                store, _, cur, records, heads = snapshot_state(home, ident)
                live_tree, entries = scan_tree(home / s["path"], s["ignorePatterns"])
                base_tree = records[cur]["tree"] if cur else None
                flags = []
                if len(heads) > 1:
                    flags.append(f"FORK/分叉({len(heads)} heads: {','.join(h[:12] for h in heads)})")
                elif len(heads) == 1 and heads[0] != cur:
                    flags.append(f"待拉取 pull ({heads[0][:12]} from {records[heads[0]]['host']})")
                if live_tree is None:
                    flags.append("工作目录不存在")
                elif (entries or base_tree is not None) and live_tree != base_tree:
                    flags.append("本地已修改 modified")
                if cur in heads and not archive_ok(store, records[cur]["archive"]):
                    flags.append("当前快照包缺失或损坏")
                    rc = 1
                snap_rows.append((ident, (cur or "-")[:12], " | ".join(flags or ["clean"])))
            except Exception as exc:
                snap_rows.append((ident, "ERROR", str(exc)))
                rc = 1
        print_rows(snap_rows)
    return rc


def run_zstd_op(args, home, cfg, ident, share):
    store, state_file, cur, records, heads = snapshot_state(home, ident, allow_missing=args.cmd == "list")
    base_tree = records[cur]["tree"] if cur in records else None
    root = home / share["path"]
    patterns = share["ignorePatterns"]

    def finish(version, published):
        if published:
            history, tips = load_history(store, version)
            prune_archives(store, history, tips, version, share.get("keep", 5))
        state_file.parent.mkdir(parents=True, exist_ok=True)
        tmp = state_file.with_suffix(".tmp")
        tmp.write_text(version)
        tmp.replace(state_file)
        if published:
            try_rescan(home, f"easync-{ident}")

    if args.cmd == "list":
        rows = []
        for k in sorted(records, key=lambda x: (records[x]["time"], x), reverse=True):
            r = records[k]
            cached = "cached" if (store / f"{r['archive']}.tar.zst").is_file() else "missing"
            mark = " ".join(x for x in ("*" if k in heads else "", "local" if k == cur else "") if x)
            rows.append((k[:12], r["host"], r["time"], cached, mark))
        print_rows(rows)
        return

    if args.cmd == "push":
        require(not heads or heads == [cur], "存在远端新快照或分叉，请先 eznc pull")
        tree_hash, entries = scan_tree(root, patterns)
        require(tree_hash is not None and entries, f"目录不存在或为空: {root}")
        if tree_hash == base_tree and archive_ok(store, records[cur]["archive"]):
            print(f"{ident}: 无新改动 (unchanged)")
            return
        store.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=store.parent) as tmp:
            staged_tar = Path(tmp) / "pack.tar.zst"
            pack_zstd(root, entries, staged_tar)
            require(scan_tree(root, patterns)[0] == tree_hash, "打包期间目录仍在变化，请先退出应用后重试")
            archive_hash = sha256_file(staged_tar)
            staged_tar.replace(store / f"{archive_hash}.tar.zst")
        if tree_hash == base_tree and archive_hash == records[cur]["archive"]:
            try_rescan(home, f"easync-{ident}")
            print(f"{ident} repaired {cur[:12]}")
            return
        ver = publish_record(store, cfg["hostName"], heads, archive_hash, tree_hash)
        finish(ver, published=True)
        print(f"{ident} pushed {ver[:12]}")
        return

    require(heads, "尚无可用快照")
    prefix = args.choose
    if prefix is None and len(heads) > 1:
        print(f"{ident}: 检测到双端离线分叉，请选择要保留的完整快照：")
        for i, h in enumerate(heads, 1):
            print(f"  [{i}] {h[:12]}  {records[h]['host']}  {records[h]['time']}")
        sel = input("输入序号或版本前缀（回车取消）: ").strip()
        require(sel, "存在分叉，未作选择已取消")
        prefix = heads[int(sel) - 1] if sel.isdecimal() and 1 <= int(sel) <= len(heads) else sel
    if prefix is None:
        chosen = heads[0]
    else:
        matches = [k for k in records if k.startswith(prefix)]
        require(prefix and len(matches) == 1, f"候选版本不存在或前缀不唯一: {prefix}")
        chosen = matches[0]

    rec = records[chosen]
    zst = store / f"{rec['archive']}.tar.zst"
    require(zst.is_file(), "快照包缺失，可能已清理或仍在传输中")
    require(sha256_file(zst) == rec["archive"], f"快照包校验失败: {zst}")

    live_tree, entries = scan_tree(root, patterns)
    if live_tree is not None and (entries or base_tree is not None) and live_tree not in (base_tree, rec["tree"]):
        if not args.discard_local:
            print(f"{ident}: 检测到本地目录有未提交改动\n  目标快照: {rec['host']}  {rec['time']}")
            require(input("输入 discard 丢弃本地未提交改动并替换为该快照（其他输入取消）: ").strip() == "discard",
                    "已取消，保留本地未提交改动")
    if live_tree != rec["tree"]:
        install_zstd(zst, rec["tree"], root, patterns, live_tree)

    publish = heads != [chosen]
    if publish:
        chosen = publish_record(store, cfg["hostName"], heads, rec["archive"], rec["tree"])
    finish(chosen, published=publish)
    print(f"{ident} -> {chosen[:12]} ({rec['host']})")


# --- CLI 入口 ---

def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(prog="eznc", description="查看 EasyTier/Syncthing 状态，或收发 zstd 整包快照")
    parser.add_argument("config", type=Path, help=argparse.SUPPRESS)
    sub = parser.add_subparsers(dest="cmd")
    sub.add_parser("status")
    sub.add_parser("_configure")
    sub.add_parser("_watch")
    p = sub.add_parser("reset", help="重置本机目录索引并重连对端")
    p.add_argument("id", nargs="?")
    for name, desc in (("pause", "暂停指定共享的同步"), ("resume", "恢复指定共享的同步")):
        sub.add_parser(name, help=desc).add_argument("id")
    p = sub.add_parser("restore", help="补回直连共享缺失文件，或选择单个文件的历史版本")
    p.add_argument("id")
    p.add_argument("file", nargs="?", help="共享内的相对文件路径")
    for name, desc in (("push", "发布快照"), ("pull", "接收或回滚快照"), ("list", "列出快照")):
        p = sub.add_parser(name, help=desc)
        p.add_argument("id", nargs="?")
        if name == "pull":
            p.add_argument("--discard-local", action="store_true", help="丢弃本地未提交改动并覆盖")
            p.add_argument("--choose", metavar="PREFIX", help="指定分支或历史快照的版本前缀")

    args = parser.parse_args()
    home = Path.home()
    cfg = json.loads(args.config.read_text())
    if args.cmd in (None, "status"):
        return cmd_status(home, cfg)
    if args.cmd in ("_configure", "_watch"):
        try:
            if args.cmd == "_watch":
                return watch(home, cfg)
            require(cfg["shares"], "本机没有启用的同步资源")
            api = SyncthingAPI(home, retries=40)
            configure(api, home, cfg, api.call("GET", "/rest/system/status")["myID"])
        except (OSError, ValueError, EOFError, ET.ParseError, http.client.HTTPException) as exc:
            print(f"Syncthing: {exc}", file=sys.stderr)
            return 1
        return 0
    if args.cmd in ("reset", "pause", "resume", "restore"):
        if not cfg["shares"]:
            print("本机没有启用的同步资源", file=sys.stderr)
            return 1
        if args.id is not None and args.id not in cfg["shares"]:
            parser.error(f"未知同步资源: {args.id} (可选: {', '.join(cfg['shares'])})")
        try:
            if args.cmd == "reset":
                return cmd_reset(args, home, cfg)
            share = cfg["shares"][args.id]
            api = SyncthingAPI(home)
            if args.cmd == "restore":
                require(share["mode"] == "direct", "仅支持 direct 共享，zstd 请使用 eznc pull")
                restore_versions(api, home, args.id, share, args.file)
            else:
                set_paused(api, home, args.id, share, args.cmd == "pause")
            return 0
        except (OSError, ValueError, EOFError, ET.ParseError, http.client.HTTPException) as exc:
            print(f"Syncthing: {exc}", file=sys.stderr)
            return 1

    zstd_shares = {k: s for k, s in cfg["shares"].items() if s["mode"] == "zstd"}
    if not zstd_shares:
        print('当前主机未配置 mode = "zstd" 的快照资源', file=sys.stderr)
        return 1
    if args.id is not None and args.id not in zstd_shares:
        parser.error(f"未知 zstd 快照资源: {args.id} (可选: {', '.join(zstd_shares)})")

    lock_dir = home / ".local/state/easync"
    lock_dir.mkdir(parents=True, exist_ok=True)
    failed = False
    with (lock_dir / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for ident in ([args.id] if args.id else list(zstd_shares)):
            try:
                run_zstd_op(args, home, cfg, ident, zstd_shares[ident])
            except (OSError, ValueError, RuntimeError, EOFError, tarfile.TarError, subprocess.CalledProcessError) as exc:
                print(f"{ident}: {exc}", file=sys.stderr)
                failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
