import argparse
import base64
import fcntl
import fnmatch
import hashlib
import http.client
import ipaddress
import json
import os
import re
import shutil
import socket
import ssl
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.parse
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path

HASH = re.compile(r"[0-9a-f]{64}")
AUTO_IGNORE = {".stfolder", ".stversions"}


def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def fmt_bytes(n):
    if n >= 1048576:
        return f"{n / 1048576:.1f} MiB"
    if n >= 1024:
        return f"{n / 1024:.1f} KiB"
    return f"{n} B"


def sha256_file(path):
    st = path.lstat()
    require(stat.S_ISREG(st.st_mode), f"非普通文件: {path}")
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, sock_path, timeout=5):
        super().__init__("syncthing.local", timeout=timeout)
        self.sock_path = sock_path

    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(self.timeout)
        self.sock.connect(self.sock_path)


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

    def call(self, method, path, payload=None, timeout=5):
        for attempt in range(self.retries):
            try:
                if not self.api_key:
                    self._load_key()
                if self.gui_addr.startswith("unix://"):
                    conn = UnixHTTPConnection(self.gui_addr.removeprefix("unix://"), timeout=timeout)
                    url_path = path
                else:
                    u = urllib.parse.urlsplit(self.gui_addr)
                    require(u.scheme == "http" and u.hostname in ("localhost", "127.0.0.1", "::1"),
                            "Syncthing API 仅允许本机地址或 Unix 套接字")
                    conn = http.client.HTTPConnection(u.hostname, u.port or 8384, timeout=timeout)
                    url_path = u.path.rstrip("/") + path
                try:
                    data = json.dumps(payload).encode() if payload is not None else None
                    conn.request(method, url_path, body=data,
                                 headers={"X-API-Key": self.api_key, "Content-Type": "application/json"})
                    resp = conn.getresponse()
                    body = resp.read()
                finally:
                    conn.close()
                require(200 <= resp.status < 300, f"Syncthing HTTP {resp.status}: {path}")
                return json.loads(body) if body else None
            except (OSError, http.client.HTTPException, ET.ParseError, json.JSONDecodeError, ValueError):
                if attempt + 1 >= self.retries:
                    raise
                self.api_key = None
                time.sleep(0.25)


def discover_id(api, address):
    # The certificate is only a candidate until the user verifies its ID.
    pem = ssl.get_server_certificate((str(ipaddress.IPv4Address(address)), 22000), timeout=5)
    digest = hashlib.sha256(ssl.PEM_cert_to_DER_cert(pem)).digest()
    raw = base64.b32encode(digest).decode().rstrip("=")
    result = api.call("GET", f"/rest/svc/deviceid?id={raw}")
    require(result.get("id"), "无法确认远端设备 ID")
    return result["id"]


def paired_devices(devices, peers, my_id, host, pair_id):
    addresses = {name: f"tcp://{p['address']}:22000" for name, p in peers.items()}
    if host:
        old = [key for key, d in devices.items() if key != my_id and d.get("name") == host]
        if pair_id:
            require(pair_id != my_id, "不能与本机配对")
            direct_old = [key for key in old if not devices[key].get("introducedBy")]
            require(not direct_old or direct_old == [pair_id], f"{host} 的身份已改变，请先核实并取消旧配对")
            for stale in set(old) - {pair_id}:
                del devices[stale]
            require(pair_id not in devices or pair_id in old, "该设备已绑定其他主机")
            devices.setdefault(pair_id, {"deviceID": pair_id}).update(
                name=host, addresses=[addresses[host]], introducedBy="")
        else:
            require(len(old) == 1, f"{host} 尚未配对或名称不唯一")
            del devices[old[0]]

    paired = {}
    introducers = set()
    for key, device in list(devices.items()):
        if key == my_id or device.get("introducedBy"):
            continue
        name = device.get("name")
        peer = peers.get(name)
        if not peer:
            device["introducer"] = False
            continue
        require(name not in paired, f"{name} 存在多个设备 ID，请在 Syncthing 中核对")
        paired[name] = key
        is_intro = bool(peer["introducer"])
        if is_intro:
            introducers.add(key)
        device.update(addresses=[addresses[name]], introducer=is_intro,
                      autoAcceptFolders=False, allowedNetworks=[peer["address"] + "/32"])

    for key, device in list(devices.items()):
        source = device.get("introducedBy")
        if key == my_id or not source:
            continue
        name = device.get("name")
        peer = peers.get(name)
        if not peer or source not in introducers:
            if name in peers or source not in devices or not devices[source].get("introducer"):
                del devices[key]
            continue
        require(name not in paired, f"{name} 存在多个设备 ID，请在 Syncthing 中核对")
        paired[name] = key
        device.update(addresses=[addresses[name]], introducer=False,
                      autoAcceptFolders=False, allowedNetworks=[peer["address"] + "/32"])
    return paired


def configure(api, cfg, my_id, host=None, pair_id=None):
    conf = api.call("GET", "/rest/config")
    devices = {d["deviceID"]: d for d in conf["devices"]}
    paired = paired_devices(devices, cfg["peers"], my_id, host, pair_id)
    existing = {f["id"]: f for f in conf["folders"] or []}
    folders = [f for fid, f in existing.items() if fid not in cfg["managedFolders"]]
    for fid, spec in cfg["folders"].items():
        settings = spec.copy()
        hosts = settings.pop("hosts")
        ignores = settings.pop("ignorePatterns")
        folder = existing.get(fid, {"id": fid, "label": fid, "devices": []})
        members = {m["deviceID"]: m for m in folder["devices"] or []}
        if ignores is not None and not folder.get("paused") and (not host or fid not in existing):
            # Install ignores before sharing a newly added directory with existing peers.
            if fid not in existing:
                api.call("POST", "/rest/config/folders", {**folder, **settings})
            q_fid = urllib.parse.quote(fid, safe="")
            api.call("POST", f"/rest/db/ignores?folder={q_fid}", {"ignore": ignores})
        allowed = [{"deviceID": my_id}]
        for name in hosts:
            key = paired.get(name)
            if not key:
                continue
            member = members.get(key, {"deviceID": key})
            source = devices[key].get("introducedBy")
            if source:
                # Accept only the specific share granted by the configured introducer.
                if not devices.get(source, {}).get("introducer") or member.get("introducedBy") != source:
                    continue
            elif key == pair_id:
                member.pop("introducedBy", None)
            allowed.append(member)
        folder.update(settings, devices=allowed)
        folders.append(folder)
    conf.update(devices=list(devices.values()), folders=folders)
    api.call("PUT", "/rest/config", conf)


def cmd_device(args, home, cfg):
    require(cfg["ready"], "本机没有启用的同步资源")
    api = SyncthingAPI(home, retries=40 if args.cmd == "_configure" else 1)
    my_id = api.call("GET", "/rest/system/status")["myID"]
    if args.cmd == "id":
        print(my_id)
        return
    if args.cmd == "_configure":
        configure(api, cfg, my_id)
        return
    host = args.host
    require(host in cfg["peers"], f"未授权的对端: {host}")
    peer = cfg["peers"][host]
    key = None
    if args.cmd == "pair":
        key = discover_id(api, peer["address"])
        print(f"{host} ({peer['address']})  设备 ID: {key}")
        print("共享目录:", ", ".join(fid for fid, s in cfg["folders"].items() if host in s["hosts"]))
        if peer["introducer"]:
            print("此设备是介绍人，能向共同共享的目录引入其他设备。")
        prompt = "请与对方 easync id 核对，确认信任？[y/N] "
    else:
        prompt = f"确认取消与 {host} 的配对？[y/N] "
    require(input(prompt).strip().lower() == "y", "已取消")
    configure(api, cfg, my_id, host, key)
    print(host, "已在本机配对，请确认对端也已配对" if key else "已取消本机配对")


def try_rescan(home, folder_id):
    try:
        api = SyncthingAPI(home)
        q = f"?folder={urllib.parse.quote(folder_id, safe='')}"
        api.call("POST", f"/rest/db/scan{q}", timeout=3)
    except Exception:
        pass


def is_ignored(rel_posix, patterns):
    parts = rel_posix.split("/")
    if any(p in AUTO_IGNORE or p.startswith(".syncthing.") or p.startswith("~syncthing~") for p in parts):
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
    manifest = {}
    entries = []

    def walk(cur):
        for p in sorted(cur.iterdir(), key=lambda x: x.name):
            rel = p.relative_to(root).as_posix()
            if is_ignored(rel, patterns):
                if replacing:
                    mode = p.lstat().st_mode
                    if (p.name == "session.lock" and stat.S_ISREG(mode)) or p.name == ".stfolder":
                        continue
                    if p.name == ".stversions" and stat.S_ISDIR(mode) and not any(p.iterdir()):
                        continue
                    raise ValueError(f"拒绝删除忽略项，请先移出目录: {p}")
                continue
            mode = p.lstat().st_mode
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
    digest = hashlib.sha256(json.dumps(manifest, sort_keys=True).encode()).hexdigest()
    return digest, entries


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
    try:
        def archive_filter(member, dest):
            member = tarfile.data_filter(member, dest)
            require(not is_ignored(Path(member.name).as_posix(), patterns), f"快照含忽略项: {member.name}")
            return member

        with tarfile.open(archive, "r:zst") as tf:
            tf.extractall(stage, filter=archive_filter)
        require(scan_tree(stage, patterns)[0] == expected_tree, f"快照解压校验失败: {archive.name}")
        now_tree, _ = scan_tree(target, patterns, replacing=True)
        require(now_tree == live_tree, "解压期间本地目录发生变化，已中止")
        flag = "--update=none-fail" if live_tree is None else "--exchange"
        subprocess.run(["mv", "-T", "--no-copy", flag, str(stage), str(real_target)], check=True)
    except Exception:
        shutil.rmtree(stage, ignore_errors=True)
        raise
    if live_tree is not None:
        try:
            old_tree, _ = scan_tree(stage, patterns, replacing=True)
            require(old_tree == live_tree, "切换瞬间原目录发生变化")
        except (ValueError, OSError) as exc:
            raise ValueError(f"{exc}，旧副本已保留在 {stage}") from exc
        shutil.rmtree(stage)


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
            tmp_path = Path(tmp) / dst.name
            tmp_path.write_bytes(raw)
            tmp_path.replace(dst)
    return key


def prune_archives(store, records, heads, saved, keep):
    keep_blobs = {records[k]["archive"] for k in heads}
    if saved in records:
        keep_blobs.add(records[saved]["archive"])
    # A parent is older than all its children, even when clocks disagree.
    children = dict.fromkeys(records, 0)
    for rec in records.values():
        for parent in rec["parents"]:
            children[parent] += 1
    frontier = set(heads)
    recent = set()
    while frontier and len(recent) < keep:
        key = max(frontier, key=lambda k: (records[k]["time"], k))
        frontier.remove(key)
        recent.add(records[key]["archive"])
        for parent in records[key]["parents"]:
            children[parent] -= 1
            if not children[parent]:
                frontier.add(parent)
    # Syncthing may deliver an archive before its metadata.
    expired = {rec["archive"] for rec in records.values()} - keep_blobs - recent
    for archive in store.glob("*.tar.zst"):
        if archive.name.removesuffix(".tar.zst") in expired:
            archive.unlink(missing_ok=True)


def save_head(state_file, version):
    state_file.parent.mkdir(parents=True, exist_ok=True)
    tmp = state_file.with_suffix(".tmp")
    tmp.write_text(version)
    tmp.replace(state_file)


def confirm_discard(ident, target_rec, force):
    if force:
        return
    print(f"{ident}: 检测到本地存档有未提交改动（可能误开过旧档）")
    print(f"  目标快照: {target_rec['host']}  {target_rec['time']}")
    ans = input("输入 discard 丢弃本地未提交改动并替换为该快照（其他输入取消）: ").strip()
    require(ans == "discard", "已取消，保留本地未提交改动")


def archive_intact(store, archive_hash):
    path = store / f"{archive_hash}.tar.zst"
    return path.is_file() and sha256_file(path) == archive_hash


def verify_archive_ready(store, archive_hash):
    zst = store / f"{archive_hash}.tar.zst"
    require(zst.is_file(), "快照包缺失，可能已清理或仍在传输中")
    require(sha256_file(zst) == archive_hash, f"快照包校验失败: {zst}")
    return zst


def cmd_status(home, cfg):
    rc = 0
    print("[EasyTier]")
    et = subprocess.run(["easytier-cli", "peer"], capture_output=True, text=True)
    if et.returncode == 0:
        print(et.stdout.rstrip())
    else:
        first = (et.stderr or et.stdout or "未知错误").strip().splitlines()[0]
        print(f"未连接 ({first})")
        rc = 1

    print("\n[Syncthing]")
    if not cfg["ready"]:
        print("未启动（本机没有启用的同步资源）")
    else:
        try:
            api = SyncthingAPI(home)
            my_id = api.call("GET", "/rest/system/status")["myID"]
            conns = api.call("GET", "/rest/system/connections").get("connections", {})
            devs = {d["deviceID"]: (d.get("name") or d["deviceID"][:7]) +
                    (" (介绍人)" if d.get("introducer") else "")
                    for d in api.call("GET", "/rest/config/devices") if d["deviceID"] != my_id}
            if not devs:
                print("尚未配对，请运行 easync pair <主机名>")
            folders = api.call("GET", "/rest/config/folders") or []
            if not folders:
                print("(无同步目录)")
            for f in folders:
                fid = f["id"]
                if f.get("paused"):
                    print(f"{fid}  local: Paused")
                    continue
                q_fid = urllib.parse.quote(fid, safe="")
                st = api.call("GET", f"/rest/db/status?folder={q_fid}")
                err = st.get("invalid") or st.get("error") or (f"pullErrors={st['pullErrors']}" if st.get("pullErrors") else "")
                if err:
                    print(f"{fid}  local: ERROR ({err})")
                elif st.get("state") == "idle" and st.get("needTotalItems", 0) == 0:
                    print(f"{fid}  local: Up to Date ({st.get('localFiles', 0)} files)")
                else:
                    print(f"{fid}  local: {st.get('state')} (need {st.get('needTotalItems', 0)} items, {fmt_bytes(st.get('needBytes', 0))})")
                peers = [d["deviceID"] for d in f.get("devices", []) if d["deviceID"] != my_id]
                for did in peers:
                    q_did = urllib.parse.quote(did, safe="")
                    comp = api.call("GET", f"/rest/db/completion?folder={q_fid}&device={q_did}")
                    online = "online " if conns.get(did, {}).get("connected") else "offline"
                    need = comp.get("needItems", 0) + comp.get("needDeletes", 0)
                    name = devs.get(did, did[:7])
                    if need == 0 and comp.get("needBytes", 0) == 0:
                        print(f"  {name}  {online}  Up to Date (100%)")
                    else:
                        pct = comp.get("completion", 0.0)
                        print(f"  {name}  {online}  {pct:.1f}% ({fmt_bytes(comp.get('needBytes', 0))}, {need} items pending)")
        except Exception as exc:
            print(f"状态查询失败: {exc}")
            rc = 1

    zstd_shares = cfg.get("zstdShares", {})
    if zstd_shares:
        print("\n[Snapshots]")
        for ident, s in zstd_shares.items():
            try:
                store, _, cur, records, heads = snapshot_state(home, ident)
                live_tree, entries = scan_tree(home / s["path"], s["ignorePatterns"])
                base_tree = records[cur]["tree"] if cur else None
                flags = []
                if len(heads) > 1:
                    flags.append(f"FORK/分叉({len(heads)} heads: {','.join(h[:12] for h in heads)})")
                elif len(heads) == 1 and heads[0] != cur:
                    h = heads[0]
                    flags.append(f"待拉取 pull ({h[:12]} from {records[h]['host']})")
                if live_tree is None:
                    flags.append("工作目录不存在")
                elif (entries or base_tree is not None) and live_tree != base_tree:
                    flags.append("本地已修改 modified")
                if cur in heads and not archive_intact(store, records[cur]["archive"]):
                    flags.append("当前快照包缺失或损坏")
                    rc = 1
                if not flags:
                    flags.append("clean")
                print(f"{ident}  local: {(cur or '-')[:12]}  {' | '.join(flags)}")
            except Exception as exc:
                print(f"{ident}  ERROR: {exc}")
                rc = 1
    return rc


def snapshot_state(home, ident, *, allow_missing=False):
    store = home / ".local/share/easync" / ident
    state_file = home / ".local/state/easync" / f"{ident}.head"
    cur = state_file.read_text().strip() if state_file.is_file() else None
    records, heads = load_history(store, None if allow_missing else cur)
    return store, state_file, cur, records, heads


def run_zstd_op(args, home, cfg, ident, share):
    store, state_file, cur, records, heads = snapshot_state(home, ident, allow_missing=args.cmd in ("list", "export"))
    base_tree = records[cur]["tree"] if cur in records else None
    root = home / share["path"]
    patterns = share["ignorePatterns"]

    def finish(version, published):
        history, tips = load_history(store, version) if published else (records, heads)
        prune_archives(store, history, tips, version, share.get("keep", 5))
        save_head(state_file, version)
        if published:
            try_rescan(home, f"easync-{ident}")

    if args.cmd == "list":
        for k in sorted(records.keys(), key=lambda x: (records[x]["time"], x), reverse=True):
            r = records[k]
            cached = "cached" if (store / f"{r['archive']}.tar.zst").is_file() else "missing"
            mark = "*" if k in heads else " "
            loc = "local" if k == cur else ""
            print(f"{k[:12]}  {r['host']}  {r['time']}  {cached}  {mark} {loc}".rstrip())
        return

    if args.cmd == "push":
        require(not heads or heads == [cur], "存在远端新快照或分叉，请先 easync pull")
        tree_hash, entries = scan_tree(root, patterns)
        require(tree_hash is not None and entries, f"目录不存在或为空: {root}")
        if tree_hash == base_tree and archive_intact(store, records[cur]["archive"]):
            print(f"{ident}: 无新改动 (unchanged)")
            return
        store.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=store.parent) as tmp:
            staged_tar = Path(tmp) / "pack.tar.zst"
            pack_zstd(root, entries, staged_tar)
            require(scan_tree(root, patterns)[0] == tree_hash, "打包期间目录仍在变化，请先退出游戏后重试")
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
    if args.cmd == "pull":
        prefix = args.choose
        if prefix is None and len(heads) > 1:
            print(f"{ident}: 检测到双端离线分叉，请选择要保留的完整存档快照：")
            for i, h in enumerate(heads, 1):
                r = records[h]
                print(f"  [{i}] {h[:12]}  {r['host']}  {r['time']}")
            sel = input("输入序号或版本前缀（回车取消）: ").strip()
            require(sel, "存在分叉，未作选择已取消")
            prefix = heads[int(sel) - 1] if sel.isdecimal() and 1 <= int(sel) <= len(heads) else sel
        if prefix is None:
            prefix = heads[0]
        candidates = heads
    else:
        if args.cmd == "restore":
            require(len(heads) == 1, "存在分叉，请先 easync pull 选择版本，或用 easync export 导出副本")
        prefix = args.version
        candidates = records

    matches = [k for k in candidates if k.startswith(prefix)]
    require(prefix and len(matches) == 1, f"候选版本不存在或前缀不唯一: {prefix}")
    chosen = matches[0]
    rec = records[chosen]
    zst = verify_archive_ready(store, rec["archive"])
    if args.cmd == "export":
        target = args.destination.expanduser()
        require(not os.path.lexists(target), f"导出路径已存在: {target}")
        target = target.resolve()
        protected = [store.parent, state_file.parent, home / ".local/state/syncthing"]
        paths = cfg.get("sharePaths") or [s["path"] for s in cfg["zstdShares"].values()]
        protected.extend(home / path for path in paths)
        for path in protected:
            resolved = path.resolve()
            require(not (target.is_relative_to(resolved) or resolved.is_relative_to(target)),
                    f"导出目标与同步目录或状态目录重叠: {path}")
        install_zstd(zst, rec["tree"], target, patterns, None)
        print(f"{ident} exported {chosen[:12]} -> {target}")
        return

    live_tree, entries = scan_tree(root, patterns)
    if live_tree is not None and (entries or base_tree is not None) and live_tree != base_tree and live_tree != rec["tree"]:
        confirm_discard(ident, rec, args.discard_local)
    if live_tree != rec["tree"]:
        install_zstd(zst, rec["tree"], root, patterns, live_tree)

    publish = args.cmd == "restore" or len(heads) > 1
    if publish:
        chosen = publish_record(store, cfg["hostName"], heads, rec["archive"], rec["tree"])
    finish(chosen, published=publish)
    if args.cmd == "restore":
        print(f"{ident} restored {chosen[:12]}")
    else:
        print(f"{ident} -> {chosen[:12]} ({rec['host']})")


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(prog="easync", description="查看 EasyTier/Syncthing 状态，或收发 zstd 整包快照")
    parser.add_argument("config", type=Path, help=argparse.SUPPRESS)
    sub = parser.add_subparsers(dest="cmd")
    sub.add_parser("status")
    sub.add_parser("id", help="查看本机设备 ID")
    for name, desc in (("pair", "核对并添加对端"), ("unpair", "取消配对")):
        sub.add_parser(name, help=desc).add_argument("host")
    sub.add_parser("_configure")
    for name, desc in (("push", "发布快照"), ("pull", "接收快照"), ("list", "列出快照"),
                       ("restore", "恢复历史快照并发布为新版本"), ("export", "导出历史快照到全新目录")):
        p = sub.add_parser(name, help=desc)
        historical = name in ("restore", "export")
        p.add_argument("id", nargs=None if historical else "?")
        if historical:
            p.add_argument("version")
        if name in ("pull", "restore"):
            p.add_argument("--discard-local", action="store_true", help="丢弃本地未提交改动并覆盖")
        if name == "pull":
            p.add_argument("--choose", metavar="PREFIX", help="指定要保留的分支顶端版本前缀")
        if name == "export":
            p.add_argument("destination", type=Path)

    args = parser.parse_args()
    home = Path.home()
    cfg = json.loads(args.config.read_text())
    if args.cmd in (None, "status"):
        return cmd_status(home, cfg)
    if args.cmd in ("id", "pair", "unpair", "_configure"):
        try:
            cmd_device(args, home, cfg)
        except (OSError, ValueError, EOFError, ET.ParseError, http.client.HTTPException) as exc:
            print(f"Syncthing: {exc}", file=sys.stderr)
            return 1
        return 0

    zstd_shares = cfg.get("zstdShares", {})
    if not zstd_shares:
        print("当前主机未配置 mode = \"zstd\" 的快照资源", file=sys.stderr)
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
