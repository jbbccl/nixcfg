import argparse
import json
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path
from urllib.parse import quote


def history(cli, root, hosts, key):
    for host in hosts:
        folder = root / host / key
        if not (folder / "mapping.yaml").is_file():
            continue
        data = subprocess.check_output([*cli, "backups", "--api", "--path", folder.parent, "--", key.name])
        for version in json.loads(data)["games"].get(key.name, {}).get("backups", []):
            ident = version["name"]
            when = datetime.fromisoformat(version["when"]).astimezone()
            yield when, host, ident, (folder / ident).is_file()


def select_source(parser, args, rows):
    # Ludusavi 按清单顺序返回版本，末项是该主机的最新版本。
    latest = {}
    for when, host, ident, cached in rows:
        if not args.backup or args.backup == ident:
            latest[host] = (when, ident, cached)
    choices = []
    for host, (when, ident, cached) in latest.items():
        if cached:
            choices.append((host, ident))
        else:
            print(f"{host} 的 {ident} 尚未同步或已缺失", file=sys.stderr)
    if not choices:
        parser.error("没有可用的来源版本，请检查同步状态或用 --from 指定主机")
    if len(choices) == 1:
        return choices[0]
    for i, (host, ident) in enumerate(choices, 1):
        print(f"[{i}] {host}  {latest[host][0]:%F %T}  {ident}")
    try:
        index = int(input("选择来源序号（回车取消）："))
    except (EOFError, ValueError):
        parser.error("已取消，可用 --from 指定来源")
    if not 1 <= index <= len(choices):
        parser.error("无效的来源序号")
    return choices[index - 1]


def main():
    exe, raw = sys.argv[1:3]
    config = json.loads(raw)
    hosts = config.pop("hosts")
    parser = argparse.ArgumentParser(prog="ludu", description="按目录或短名交接 Ludusavi 存档")
    commands = parser.add_subparsers(dest="command", required=True)
    cmd = commands.add_parser("map", help="将本机存档目录绑定到短名")
    cmd.add_argument("path", type=Path)
    cmd.add_argument("alias", help="如 mc/save1")
    commands.add_parser("unmap", help="解除本机映射，保留存档和备份").add_argument("alias")
    for name in ("push", "list", "pull"):
        cmd = commands.add_parser(name)
        cmd.add_argument("path", type=Path, help="本机存档目录或已映射的 /短名")
        if name != "list":
            cmd.add_argument("--preview", action="store_true")
        if name == "pull":
            cmd.add_argument("--from", dest="source", choices=hosts, help="指定来源主机")
            cmd.add_argument("--backup", help="指定历史版本 ID")
    args = parser.parse_args(sys.argv[3:])
    binding = args.command in ("map", "unmap")
    key = Path((args.alias if binding else str(args.path)).lstrip("/"))
    # 短名编码为单个文件名，嵌套短名不会穿过已有的目录链接。
    link = Path.home() / ".local/state/ludu" / quote(str(key), safe="")
    if args.command == "unmap":
        if not link.is_symlink():
            parser.error("短名未绑定")
        link.unlink()
        return 0
    if args.command == "map":
        path = args.path.expanduser().resolve()
    elif args.path.is_absolute() and link.is_symlink():
        path = link.resolve()
    else:
        if args.path.is_absolute() and key.parts and not (Path("/") / key.parts[0]).exists():
            parser.error("短名未绑定，请先用 ludu map 绑定本机目录")
        path = args.path.expanduser().resolve()
        key = Path(path.name)
    if not key.parts or any(not p.strip("_") or p.strip() != p or p.startswith(".") or p.endswith(".")
                            for p in key.parts):
        parser.error("请使用普通存档目录名，避免 Ludusavi 重命名")
    if any(c in str(path) for c in '\\*?[]<>') or any(c in str(key) for c in '\\*?[]<>:"|'):
        parser.error("路径含通配符或 Ludusavi 保留字符")

    local = Path(config["backup"]["path"])
    root = local.parent.resolve()
    if path.is_relative_to(root) or root.is_relative_to(path):
        parser.error("存档目录与备份目录不能重叠")
    if any((p / ".stfolder").exists() for p in (path, *path.parents)):
        parser.error("请使用 Syncthing 共享之外的存档副本")
    if args.command == "map":
        if link.is_symlink():
            parser.error(f"短名已绑定，请先执行 ludu unmap /{key}")
        if (Path("/") / key).exists() or (path.exists() and not path.is_dir()):
            parser.error("短名与实际路径冲突，或本机存档不是目录")
        link.parent.mkdir(parents=True, exist_ok=True)
        link.symlink_to(path)
        print(f"/{key} -> {path}")
        return 0

    for host in hosts:
        folder = root / host / key
        if folder.resolve() != folder:
            parser.error(f"备份路径含软链接: {folder}")
    if args.command == "push":
        if not path.is_dir() or not any(path.iterdir()):
            parser.error("存档目录不存在或为空")
        if any(p.is_symlink() or p.name == ".stfolder" for p in path.rglob("*")):
            parser.error("存档内含软链接或 Syncthing 共享")
        config["backup"]["filter"] = {"ignoredPaths": [str(path / "session.lock")]}
    if args.command == "pull" and not args.preview and path.exists():
        if not path.is_dir() or any(path.iterdir()):
            parser.error("请先移走旧存档，避免覆盖或混入旧文件")

    name = key.name
    config["backup"]["path"] = str(local / key.parent)
    config["customGames"] = [{"name": name, "files": [str(path)]}]
    config["redirects"] = [{"kind": "bidirectional", "source": str(path), "target": f"/ludusavi/{key}"}]
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / "config.yaml").write_text(json.dumps(config))
        cli = [exe, "--config", tmp]
        if args.command == "list":
            print("HOST\tTIME\t\t\tVERSION")
            for when, host, ident, cached in sorted(history(cli, root, hosts, key), reverse=True):
                print(f"{host}\t{when:%F %T}\t{ident}" + ("" if cached else "  [缺失]"))
            return 0
        if args.command == "pull":
            sources = [args.source] if args.source else [h for h in hosts if h != local.name]
            host, ident = select_source(parser, args, history(cli, root, sources, key))
            command = [*cli, "restore", "--path", root / host / key.parent, "--backup", ident]
        else:
            command = [*cli, "backup"]
        if args.preview:
            command.append("--preview")
        elif args.command == "pull":
            # 未匹配重定向的旧清单可能指向原机的绝对路径。
            preview = subprocess.check_output([*command, "--preview", "--api", "--", name])
            game = json.loads(preview)["games"][name]
            if game["registry"] or not game["files"] or any(path not in Path(p).resolve().parents for p in game["files"]):
                parser.error("备份内容为空或恢复路径超出存档目录")
        return subprocess.call([*command, "--", name])


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"ludu: {exc}")
