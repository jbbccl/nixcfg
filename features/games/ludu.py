import argparse
import json
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path


def history(cli, root, hosts, name):
    for host in hosts:
        folder = root / host / name
        if not (folder / "mapping.yaml").is_file():
            continue
        data = subprocess.check_output([*cli, "backups", "--api", "--path", root / host, "--", name])
        for version in json.loads(data)["games"].get(name, {}).get("backups", []):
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
    parser = argparse.ArgumentParser(prog="ludu", description="按目录名交接 Ludusavi 存档")
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("push", "list", "pull"):
        cmd = commands.add_parser(name)
        cmd.add_argument("path", type=Path, help="本机存档目录")
        if name != "list":
            cmd.add_argument("--preview", action="store_true")
        if name == "pull":
            cmd.add_argument("--from", dest="source", choices=hosts, help="指定来源主机")
            cmd.add_argument("--backup", help="指定历史版本 ID")
    args = parser.parse_args(sys.argv[3:])
    path = args.path.expanduser().resolve()
    name = path.name
    if not name.strip("_") or name.strip() != name or name.startswith(".") or name.endswith("."):
        parser.error("请使用普通存档目录名，避免 Ludusavi 重命名")
    if any(c in str(path) for c in '\\*?[]<>') or any(c in name for c in ':"|'):
        parser.error("路径含通配符或 Ludusavi 保留字符")

    local = Path(config["backup"]["path"])
    root = local.parent.resolve()
    if path.is_relative_to(root) or root.is_relative_to(path):
        parser.error("存档目录与备份目录不能重叠")
    if any((p / ".stfolder").exists() for p in (path, *path.parents)):
        parser.error("请使用 Syncthing 共享之外的存档副本")

    if args.command == "push":
        if not path.is_dir() or not any(path.iterdir()):
            parser.error("存档目录不存在或为空")
        if any(p.is_symlink() or p.name == ".stfolder" for p in path.rglob("*")):
            parser.error("存档内含软链接或 Syncthing 共享")
        config["backup"]["filter"] = {"ignoredPaths": [str(path / "session.lock")]}
    if args.command == "pull" and not args.preview and path.exists():
        if not path.is_dir() or any(path.iterdir()):
            parser.error("请先移走旧存档，避免覆盖或混入旧文件")

    config["customGames"] = [{"name": name, "files": [str(path)]}]
    config["redirects"] = [{"kind": "bidirectional", "source": str(path), "target": f"/ludusavi/{name}"}]
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / "config.yaml").write_text(json.dumps(config))
        cli = [exe, "--config", tmp]
        if args.command == "list":
            print("HOST\tTIME\t\t\tVERSION")
            for when, host, ident, cached in sorted(history(cli, root, hosts, name), reverse=True):
                print(f"{host}\t{when:%F %T}\t{ident}" + ("" if cached else "  [缺失]"))
            return 0
        if args.command == "pull":
            sources = [args.source] if args.source else [h for h in hosts if h != local.name]
            host, ident = select_source(parser, args, history(cli, root, sources, name))
            command = [*cli, "restore", "--path", root / host, "--backup", ident]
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
