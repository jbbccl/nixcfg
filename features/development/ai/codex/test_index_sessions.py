import json
import os
import tempfile
import uuid
from pathlib import Path
from unittest.mock import patch

from index_sessions import missing, refresh


def test_late_rollout():
    with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, HOME=home):
        sessions = Path(home) / ".codex/sessions"
        day = sessions / "2026/12/29"
        day.mkdir(parents=True)
        codex = os.environ.get("CODEX_BIN", "codex")
        for _ in range(2):
            tid = str(uuid.uuid4())
            timestamp = "2026-12-29T12:02:03.000Z"
            meta = dict(id=tid, session_id=tid, timestamp=timestamp, cwd=home, source="cli",
                        originator="codex_cli_rs", cli_version="0.177.4", model_provider="openai",
                        history_mode="paginated", base_instructions={"text": "test"})
            msg = dict(type="message", role="user", content=[{"type": "input_text", "text": "hello"}])
            data = "".join(json.dumps(dict(timestamp=timestamp, type=kind, payload=payload)) + "\n"
                           for kind, payload in [("session_meta", meta), ("response_item", msg)])
            path = day / f"rollout-2026-12-29T12-02-03-{tid}.jsonl"
            path.with_suffix(".sync-conflict-test.jsonl").write_text(data)
            assert not list(missing(sessions))
            path.write_text(data)
            assert list(missing(sessions)) == [tid]
            refresh(codex, sessions)
            assert not list(missing(sessions)) and path.read_text() == data
        refresh("should-not-run-again", sessions)


if __name__ == "__main__":
    test_late_rollout()
