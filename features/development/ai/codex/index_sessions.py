import json
import os
import re
import sqlite3
import subprocess
import sys
from contextlib import closing
from pathlib import Path


def missing(sessions):
    # SQLite 仅用于跳过已知 ID，索引内容由 Codex 自己从 JSONL 恢复。
    db = sessions.parent / "state_5.sqlite"
    known = set()
    if db.exists():
        with closing(sqlite3.connect(db.as_uri() + "?mode=ro", uri=True)) as conn:
            known = {row[0] for row in conn.execute("SELECT id FROM threads")}

    for path in sessions.glob("????/??/??/rollout-*.jsonl"):
        match = re.fullmatch(r"rollout-\d{4}-\d\d-\d\dT\d\d-\d\d-\d\d-([0-9a-f-]{36})\.jsonl", path.name)
        if not match or match[1] in known or path.resolve() != path or not path.is_file():
            continue
        try:
            with path.open("rb") as f:
                meta = json.loads(f.readline())
            if meta["type"] == "session_meta" and meta["payload"]["id"] == match[1]:
                yield match[1]
        except (OSError, ValueError, KeyError, TypeError):
            print(f"跳过不完整的会话: {path.name}", file=sys.stderr)


def request(server, ident, method, params):
    print(json.dumps(dict(id=ident, method=method, params=params)), file=server.stdin, flush=True)
    for line in server.stdout:
        reply = json.loads(line)
        if reply.get("id") == ident:
            return reply.get("result")
    raise RuntimeError("Codex app-server 提前退出")


def refresh(codex, sessions):
    if sessions.name != "sessions":
        raise ValueError("Codex 共享目录应为 CODEX_HOME/sessions")
    ids = sorted(set(missing(sessions)))
    if not ids:
        return
    env = dict(os.environ, CODEX_HOME=str(sessions.parent))
    with subprocess.Popen([codex, "app-server"], cwd=sessions.parent, env=env,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as server:
        client = {"name": "codex-index", "version": "1"}
        if request(server, 0, "initialize", {"clientInfo": client}) is None:
            raise RuntimeError("Codex app-server 初始化失败")
        print('{"method":"initialized"}', file=server.stdin, flush=True)
        failed = 0
        for n, tid in enumerate(ids, 1):
            result = request(server, n, "thread/read", {"threadId": tid})
            if not result or result["thread"]["id"] != tid:
                failed += 1
        if failed:
            raise RuntimeError(f"有 {failed} 个会话未能补录")


if __name__ == "__main__":
    refresh(sys.argv[1], Path(sys.argv[2]).absolute())
