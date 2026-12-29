import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path

HOME = Path.home()
STORE = HOME / ".local/share/syncctl"
STATE = HOME / ".local/state/syncctl"
HASH = re.compile("[0-9a-f]{64}")
SESSION = re.compile(r"(?:\d{4}/\d{2}/\d{2}/rollout-[\w.-]+\.jsonl|[^/]+/[^/]+/session(?:\.v[1-9]\d*)?\.jsonl(?:\.zstd)?)")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def safe_path(name):
    return all(part not in ("", ".", "..") for part in name.split("/"))


def regular(path):
    require(stat.S_ISREG(path.lstat().st_mode), f"非普通文件: {path}")
    return path


def digest(path):
    with regular(path).open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def scan(root, collection):
    files = {}
    if not root.exists():
        return files

    def visit(folder):
        for path in folder.iterdir():
            name = path.relative_to(root).as_posix()
            if stat.S_ISDIR(path.lstat().st_mode):
                if not collection:
                    files[name] = None
                visit(path)
            elif not collection or SESSION.fullmatch(name):
                files[name] = digest(path)

    visit(root)
    return files


def is_push(record):
    # 旧版只有首次 push 没有父版本，单父版本也可能是 restore。
    if "command" not in record:
        return not record["parents"]
    return record.get("command") == "push" and len(record["parents"]) <= 1


def history(store, collection, saved=None):
    records = {}
    undone = set()
    for path in store.iterdir():
        if path.suffix == ".undo" and HASH.fullmatch(path.stem):
            require(regular(path).stat().st_size == 0, f"非法撤销标记: {path}")
            undone.add(path.stem)
            continue
        if path.suffix != ".json" or not HASH.fullmatch(path.stem):
            continue
        data = regular(path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == path.stem, f"版本校验失败: {path}")
        record = json.loads(data)
        require(isinstance(record, dict) and isinstance(record.get("files"), dict) and record["files"]
                and isinstance(record.get("parents"), list)
                and all(isinstance(p, str) and HASH.fullmatch(p) for p in record["parents"])
                and re.fullmatch(r"[\w.-]+", record["host"])
                and datetime.fromisoformat(record["time"]), f"非法记录: {path}")
        for name, key in record["files"].items():
            require(safe_path(name) and (key is None or HASH.fullmatch(key))
                    and (not collection or (key and SESSION.fullmatch(name))), f"非法文件: {name!r}")
        records[path.stem] = record
    parents = {p for r in records.values() for p in r["parents"]}
    require(parents <= records.keys(), "版本记录尚未传完")
    require(saved is None or saved in records, "找不到本地版本记录")
    for key in undone & records.keys():
        require(is_push(records[key]), f"非法撤销目标: {key}")

    # 离线对端可能已基于撤销版本提交，沿父链跳过撤销版本，保留后续提交。
    def active(key):
        while key in undone:
            key = next(iter(records[key]["parents"]), None)
        return key

    visible = records.keys() - undone
    heads = visible - {active(p) for key in visible for p in records[key]["parents"]}
    return records, heads, undone, active(saved)


def publish(store, host, parents, files, command):
    record = dict(host=host, command=command, time=datetime.now().astimezone().isoformat(),
                  parents=sorted(parents), files=files)
    data = json.dumps(record, sort_keys=True).encode()
    key = hashlib.sha256(data).hexdigest()
    with tempfile.NamedTemporaryFile(dir=STORE) as tmp:
        tmp.write(data)
        tmp.flush()
        os.link(tmp.name, store / (key + ".json"))
    return key


def copy_checked(src, dst, key):
    with regular(src).open("rb") as source, dst.open("xb") as out:
        shutil.copyfileobj(source, out)
    require(digest(dst) == key, f"文件校验失败: {src}")


def stage_files(store, stage, files):
    for name, key in files.items():
        dst = stage / name
        if key is None:
            dst.mkdir(parents=True, exist_ok=True)
        else:
            dst.parent.mkdir(parents=True, exist_ok=True)
            copy_checked(store / key, dst, key)


def install(store, target, files, check=None):
    target.parent.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=".syncctl-", dir=target.parent))
    try:
        stage_files(store, stage, files)
        previous = check() if check else None
        flag = "--update=none-fail" if previous is None else "--exchange"
        subprocess.run(["mv", "-T", "--no-copy", flag, stage, target], check=True)
    except (OSError, ValueError, subprocess.CalledProcessError):
        shutil.rmtree(stage)
        raise
    if previous is not None:
        require(stage.resolve() == stage and scan(stage, False) == previous,
                f"切换时目录发生变化，旧目录保留在 {stage}")
        shutil.rmtree(stage)


def pull_sessions(store, root, records, heads):
    conflicts = set()

    def sessions(files):
        groups = {}
        for name, blob in files.items():
            # DSH 同一目录中的多个 generation 必须一起判断。
            key = name if Path(name).name.startswith("rollout-") else str(Path(name).parent)
            groups.setdefault(key, {})[name] = blob
        return groups

    local = sessions(scan(root, True))
    merged = local.copy()
    for key in heads:
        for name, files in sessions(records[key]["files"]).items():
            if merged.setdefault(name, files) != files:
                conflicts.add(name)
    additions = {n: v for k in merged.keys() - local.keys() - conflicts for n, v in merged[k].items()}
    root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        stage_files(store, Path(tmp), additions)
        for name in additions:
            dst = root / name
            require(dst.resolve() == dst, f"拒绝符号链接: {dst}")
            dst.parent.mkdir(parents=True, exist_ok=True)
            os.link(Path(tmp) / name, dst)
    require(not conflicts, f"会话冲突，保留本地及历史版本: {sorted(conflicts)!r}")


def sync(args, host, ident, resource):
    collection = resource["type"] == "collection"
    root = HOME / resource["path"]
    require(root.resolve() == root, f"非法目录: {root}")
    store = STORE / ident
    store.mkdir(parents=True, exist_ok=True)
    state = STATE / (ident + ".head")
    saved = state.read_text() if state.exists() else None
    records, heads, undone, current = history(store, collection, saved)
    base = records[current]["files"] if current else {}
    cmd = args.command

    def show(key):
        r = records[key]
        return f"{key[:12]}  {r['host']}  {r['time']}  {len(r['files'])} entries"

    if cmd == "history":
        for key in sorted(records, key=lambda k: records[k]["time"], reverse=True):
            marker = "undone" if key in undone else "*" if key in heads else ""
            print(show(key), marker, "local" if key == current else "")
        return
    if cmd == "undo":
        require(saved in heads, "只能撤销当前分支顶端的 push")
        record = records[saved]
        require(record["host"] == host and is_push(record), "只能撤销可确认是本机 push 的版本")
        (store / (saved + ".undo")).touch(exist_ok=False)
        print(ident, saved[:12], "已撤销，工作目录不变，历史内容仍会同步并可导出")
        return
    if cmd == "status":
        status = "conflict" if not collection and len(heads) > 1 else ""
        print(ident, resource["type"], status, "local", (current or "-")[:12],
              "heads", ",".join(k[:12] for k in heads) or "-",
              "modified" if scan(root, collection) != base else "")
        return
    if cmd == "push":
        require(root.is_dir(), f"找不到目录: {root}")
        files = scan(root, collection)
        if files == base:
            print(ident, "unchanged")
            return
        require(files, "拒绝提交空目录")
        with tempfile.TemporaryDirectory(dir=STORE) as tmp:
            for name, key in files.items():
                if key is None:
                    continue
                blob = store / key
                if blob.exists():
                    require(digest(blob) == key, f"数据损坏: {blob}")
                else:
                    pending = Path(tmp) / key
                    copy_checked(root / name, pending, key)
                    os.link(pending, blob)
        require(scan(root, collection) == files, "目录仍在变化，请退出程序后重试")
        version = publish(store, host, [current] if current else [], files, cmd)
    elif cmd == "pull" and collection:
        pull_sessions(store, root, records, heads)
        print(ident, "ok")
        return
    else:
        require(heads or cmd == "export", "没有可用版本")
        require(not collection or cmd == "export", "会话不支持 resolve 和 restore")
        if cmd == "pull":
            require(len(heads) == 1, "存在分叉，请先 resolve")
            version = next(iter(heads))
        else:
            if cmd == "resolve":
                require(len(heads) > 1, "没有待解决的分叉")
            if cmd == "restore":
                require(len(heads) == 1, "请先解决分叉")
            prefix = args.version
            if prefix is None:
                selection = subprocess.run(
                    ["fzf", "--prompt=选择保留版本 > "],
                    input="\n".join(show(k) for k in sorted(heads)), text=True, stdout=subprocess.PIPE)
                if selection.returncode or input("应用所选版本，其他版本保留在历史中？[y/N] ").lower() != "y":
                    return
                prefix = selection.stdout.split()[0]
            matches = [k for k in records if prefix and k.startswith(prefix)]
            require(len(matches) == 1, "版本不存在或前缀不唯一")
            version = matches[0]
            require(cmd != "resolve" or version in heads, "只能选择分叉顶端版本")
        files = records[version]["files"]
        if cmd == "export":
            install(store, args.destination.absolute(), files)
            return

        def check():
            require(root.resolve() == root, f"非法目录: {root}")
            require(history(store, False)[1] == heads, "出现新版本，请重试")
            live = scan(root, False)
            require(live == base or live == files, "本地有未提交的更改，请先 push")
            return live if root.exists() else None

        previous = check()
        if previous != files:
            for key in set(base.values()) - {None}:
                require(digest(store / key) == key, f"旧版备份损坏: {key}")
            install(store, root, files, check)
        if cmd != "pull":
            version = publish(store, host, heads, files, cmd)
    tmp = state.with_suffix(".tmp")
    tmp.write_text(version)
    tmp.replace(state)
    print(ident, version[:12])


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description="先退出对应的游戏或 Agent，再提交或应用版本")
    parser.add_argument("config", type=Path, help=argparse.SUPPRESS)
    commands = parser.add_subparsers(dest="command", required=True)
    for cmd in ("status", "push", "undo", "pull", "history", "resolve", "restore", "export"):
        sub = commands.add_parser(cmd)
        if cmd == "undo":
            sub.description = "撤销本机仍在分支顶端的 push。保留工作目录和历史，文件仍会同步。"
        sub.add_argument("id", nargs="?" if cmd in ("status", "push", "pull") else None)
        if cmd in ("resolve", "restore", "export"):
            sub.add_argument("version", nargs="?" if cmd == "resolve" else None)
        if cmd == "export":
            sub.add_argument("destination", type=Path)
    args = parser.parse_args()
    config = json.loads(args.config.read_text())
    resources = config["resources"]
    paths = [STORE, STATE]
    for name, r in resources.items():
        path = HOME / r["path"]
        if (not re.fullmatch("[a-zA-Z0-9][a-zA-Z0-9_-]*", name)
                or r["type"] not in ("snapshot", "collection")
                or not safe_path(r["path"])
                or any(path.is_relative_to(p) or p.is_relative_to(path) for p in paths)):
            parser.error(f"资源名称、类型或路径无效，或目录重叠: {name}")
        paths.append(path)
    if args.id is not None and args.id not in resources:
        parser.error("未知资源")
    STATE.mkdir(parents=True, exist_ok=True)
    failed = False
    with (STATE / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for ident in [args.id] if args.id else resources:
            try:
                sync(args, config["host"], ident, resources[ident])
            except (OSError, ValueError, TypeError, KeyError, EOFError, subprocess.CalledProcessError) as exc:
                print(f"{ident}: {exc}", file=sys.stderr)
                failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
