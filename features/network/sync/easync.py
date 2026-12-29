import argparse
import fcntl
import fnmatch
import hashlib
import http.client
import json
import os
import re
import shutil
import socket
import stat
import subprocess
import sys
import tarfile
import tempfile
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
    def __init__(self, home):
        self.conf_dir = Path(os.environ.get("STCONFDIR") or (home / ".local/state/syncthing"))
        self.gui_addr = os.environ.get("STGUIADDRESS", "http://127.0.0.1:8384")
        xml_file = self.conf_dir / "config.xml"
        require(xml_file.is_file(), f"服务未运行 ({xml_file} 不存在)")
        elem = ET.parse(xml_file).find("./gui/apikey")
        require(elem is not None and elem.text, f"无法读取 API Key ({xml_file})")
        self.api_key = elem.text

    def call(self, method, path, timeout=5):
        if self.gui_addr.startswith("unix://"):
            conn = UnixHTTPConnection(self.gui_addr.removeprefix("unix://"), timeout=timeout)
            url_path = path
        else:
            u = urllib.parse.urlsplit(self.gui_addr)
            conn = http.client.HTTPConnection(u.hostname, u.port or 8384, timeout=timeout)
            url_path = u.path.rstrip("/") + path
        try:
            conn.request(method, url_path, headers={"X-API-Key": self.api_key})
            resp = conn.getresponse()
            body = resp.read()
        finally:
            conn.close()
        require(200 <= resp.status < 300, f"Syncthing HTTP {resp.status}: {path}")
        return json.loads(body) if body else None


def try_rescan(home, folder_id=None):
    try:
        api = SyncthingAPI(home)
        q = f"?folder={urllib.parse.quote(folder_id, safe='')}" if folder_id else ""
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
                    if p.name == "session.lock" and stat.S_ISREG(mode):
                        continue
                    if p.name in AUTO_IGNORE and stat.S_ISDIR(mode) and not any(p.iterdir()):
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
    real_target = target.resolve() if target.is_symlink() else target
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


def load_history(store, saved):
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
    all_parents = {x for r in records.values() for x in r["parents"]}
    require(all_parents <= records.keys(), "快照元数据正在同步中，请稍候重试")
    heads = sorted(records.keys() - all_parents, key=lambda k: (records[k]["time"], k), reverse=True)
    cur = saved if saved in records else None
    return records, heads, cur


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


def verify_archive_ready(store, archive_hash):
    zst = store / f"{archive_hash}.tar.zst"
    require(zst.is_file(), "快照包正在通过 Syncthing 传输中，请稍候（可运行 easync 查看进度）")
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
        if not cfg["hasIdentity"]:
            print("未启动（本机尚未生成身份，请运行 nix run .#sync-id）")
        else:
            print("按需未启动（本机身份已就绪，尚无已配对对端）")
    else:
        try:
            api = SyncthingAPI(home)
            my_id = api.call("GET", "/rest/system/status")["myID"]
            try:
                api.call("POST", "/rest/db/scan", timeout=5)
            except Exception:
                pass
            conns = api.call("GET", "/rest/system/connections").get("connections", {})
            devs = {d["deviceID"]: (d.get("name") or d["deviceID"][:7]) for d in api.call("GET", "/rest/config/devices")}
            folders = api.call("GET", "/rest/config/folders")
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
            store = home / ".local/share/easync" / ident
            state_file = home / ".local/state/easync" / f"{ident}.head"
            saved = state_file.read_text().strip() if state_file.is_file() else None
            try:
                records, heads, cur = load_history(store, saved)
                live_tree, _ = scan_tree(home / s["path"], s["ignorePatterns"])
                base_tree = records[cur]["tree"] if cur else None
                flags = []
                if len(heads) > 1:
                    flags.append(f"FORK/分叉({len(heads)} heads: {','.join(h[:12] for h in heads)})")
                elif len(heads) == 1 and heads[0] != cur:
                    h = heads[0]
                    flags.append(f"待拉取 pull ({h[:12]} from {records[h]['host']})")
                if live_tree is not None and live_tree != base_tree:
                    flags.append("本地已修改 modified")
                if not flags:
                    flags.append("clean")
                print(f"{ident}  local: {(cur or '-')[:12]}  {' | '.join(flags)}")
            except Exception as exc:
                print(f"{ident}  ERROR: {exc}")
                rc = 1
    return rc


def run_zstd_op(args, home, cfg, ident, share):
    store = home / ".local/share/easync" / ident
    store.mkdir(parents=True, exist_ok=True)
    state_file = home / ".local/state/easync" / f"{ident}.head"
    saved = state_file.read_text().strip() if state_file.is_file() else None
    records, heads, cur = load_history(store, saved)
    base_tree = records[cur]["tree"] if cur else None
    root = home / share["path"]
    patterns = share["ignorePatterns"]
    keep = int(share.get("keep", 5))

    if args.cmd == "list":
        for k in sorted(records.keys(), key=lambda x: (records[x]["time"], x), reverse=True):
            r = records[k]
            cached = "cached" if (store / f"{r['archive']}.tar.zst").is_file() else "pruned"
            mark = "*" if k in heads else " "
            loc = "local" if k == cur else ""
            print(f"{k[:12]}  {r['host']}  {r['time']}  {cached}  {mark} {loc}".rstrip())
        return

    if args.cmd == "push":
        tree_hash, entries = scan_tree(root, patterns)
        require(tree_hash is not None and entries, f"目录不存在或为空: {root}")
        if tree_hash == base_tree and cur in heads and len(heads) <= 1:
            print(f"{ident}: 无新改动 (unchanged)")
            return
        require(len(heads) <= 1 and (not heads or cur == heads[0]), "存在远端新快照或分叉，请先 easync pull")
        with tempfile.TemporaryDirectory(dir=store.parent) as tmp:
            staged_tar = Path(tmp) / "pack.tar.zst"
            pack_zstd(root, entries, staged_tar)
            require(scan_tree(root, patterns)[0] == tree_hash, "打包期间目录仍在变化，请先退出游戏后重试")
            archive_hash = sha256_file(staged_tar)
            final_tar = store / f"{archive_hash}.tar.zst"
            if not final_tar.exists():
                staged_tar.replace(final_tar)
        parents = [cur] if cur else []
        ver = publish_record(store, cfg["hostName"], parents, archive_hash, tree_hash)
        records, heads, _ = load_history(store, ver)
        prune_archives(store, records, heads, ver, keep)
        save_head(state_file, ver)
        try_rescan(home, f"easync-{ident}")
        print(f"{ident} pushed {ver[:12]}")
        return

    if args.cmd == "pull":
        require(heads, "尚无可用快照")
        if len(heads) == 1:
            chosen = heads[0]
        else:
            prefix = args.choose
            if not prefix:
                print(f"{ident}: 检测到双端离线分叉，请选择要保留的完整存档快照：")
                for i, h in enumerate(heads, 1):
                    r = records[h]
                    print(f"  [{i}] {h[:12]}  {r['host']}  {r['time']}")
                sel = input("输入序号或版本前缀（回车取消）: ").strip()
                require(sel, "存在分叉，未作选择已取消")
                prefix = heads[int(sel) - 1] if sel.isdigit() and 1 <= int(sel) <= len(heads) else sel
            matches = [h for h in heads if h.startswith(prefix)]
            require(len(matches) == 1, f"分叉顶端不存在或前缀不唯一: {prefix}")
            chosen = matches[0]

        rec = records[chosen]
        zst = verify_archive_ready(store, rec["archive"])
        live_tree, _ = scan_tree(root, patterns)
        dirty = live_tree is not None and live_tree != base_tree and live_tree != rec["tree"]
        if dirty:
            confirm_discard(ident, rec, args.discard_local)

        if live_tree != rec["tree"]:
            install_zstd(zst, rec["tree"], root, patterns, live_tree)

        if len(heads) > 1:
            chosen = publish_record(store, cfg["hostName"], heads, rec["archive"], rec["tree"])
            records, heads, _ = load_history(store, chosen)
            try_rescan(home, f"easync-{ident}")
        prune_archives(store, records, heads, chosen, keep)
        save_head(state_file, chosen)
        print(f"{ident} -> {chosen[:12]} ({rec['host']})")
        return

    if args.cmd == "restore":
        matches = [k for k in records if k.startswith(args.version)]
        require(len(matches) == 1, f"版本不存在或前缀不唯一: {args.version}")
        target_key = matches[0]
        rec = records[target_key]
        zst = store / f"{rec['archive']}.tar.zst"
        require(zst.is_file(), f"该历史快照包已被清理或尚未传完: {target_key[:12]}")
        require(sha256_file(zst) == rec["archive"], f"快照包校验失败: {zst}")
        live_tree, _ = scan_tree(root, patterns)
        if live_tree is not None and live_tree != base_tree and live_tree != rec["tree"]:
            confirm_discard(ident, rec, args.discard_local)
        if live_tree != rec["tree"]:
            install_zstd(zst, rec["tree"], root, patterns, live_tree)
        ver = publish_record(store, cfg["hostName"], heads or ([cur] if cur else []), rec["archive"], rec["tree"])
        records, heads, _ = load_history(store, ver)
        prune_archives(store, records, heads, ver, keep)
        save_head(state_file, ver)
        try_rescan(home, f"easync-{ident}")
        print(f"{ident} restored {ver[:12]}")


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(prog="easync", description="查看 EasyTier/Syncthing 状态，或收发 zstd 整包快照")
    parser.add_argument("config", type=Path, help=argparse.SUPPRESS)
    sub = parser.add_subparsers(dest="cmd")
    sub.add_parser("status")
    for name in ("push", "pull", "list"):
        p = sub.add_parser(name)
        p.add_argument("id", nargs="?")
        if name == "pull":
            p.add_argument("--discard-local", action="store_true", help="丢弃本地未提交改动并覆盖")
            p.add_argument("--choose", metavar="PREFIX", help="分叉时直接指定要保留的版本前缀")
    rp = sub.add_parser("restore")
    rp.add_argument("id")
    rp.add_argument("version")
    rp.add_argument("--discard-local", action="store_true")

    args = parser.parse_args()
    home = Path.home()
    cfg = json.loads(args.config.read_text())
    if args.cmd in (None, "status"):
        return cmd_status(home, cfg)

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
            except (OSError, ValueError, RuntimeError, EOFError, subprocess.CalledProcessError) as exc:
                print(f"{ident}: {exc}", file=sys.stderr)
                failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
