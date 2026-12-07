"""
What Orrin just did, so "undo that" can put it back (docs/stage2-plan.md).

The last MAX_ENTRIES actions of this voice session, in $XDG_RUNTIME_DIR/orrin/history.json. Both Orrin itself (fast
path, router, local model) and its alchemos MCP server (Claude's calls) run the same alchemos_actions tools, so the
history is a small file both write under a lock. The voice loop clears it when it starts.

An entry: {"id", "ts", "tool", "args", "label", "undo": {"tool", "args"} or None, "why_not": "" or why it can't be
undone ("sent", "opened", …), "done": False until it was undone}. Stdlib only: the MCP server imports it too.
"""
import contextlib
import fcntl
import json
import os
import time
from pathlib import Path

MAX_ENTRIES = 10
MAX_AGE_S = 600            # older than this isn't undone ("too long ago")


def path():
    """ORRIN_HISTORY (tests, tools/check_all.sh) or $XDG_RUNTIME_DIR/orrin/history.json; looked up each time."""
    if os.environ.get("ORRIN_HISTORY"):
        return Path(os.environ["ORRIN_HISTORY"])
    run = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
    return run / "orrin" / "history.json"


def _read(p):
    try:
        d = json.loads(p.read_text())
        return d if isinstance(d, dict) and isinstance(d.get("entries"), list) else {"next_id": 1, "entries": []}
    except (OSError, ValueError):
        return {"next_id": 1, "entries": []}


@contextlib.contextmanager
def _edit():
    p = path()
    p.parent.mkdir(parents=True, exist_ok=True)
    with open(p.with_suffix(".lock"), "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        d = _read(p)
        yield d
        tmp = p.with_suffix(".tmp")
        tmp.write_text(json.dumps(d, ensure_ascii=False))
        tmp.replace(p)


def entries():
    """Newest last."""
    return _read(path())["entries"]


def push(tool, args, label="", undo=None, why_not=""):
    """Record one action. undo: {"tool", "args"} that reverts it, or None with why_not. → the entry."""
    with _edit() as d:
        e = {"id": d["next_id"], "ts": time.time(), "tool": tool, "args": args or {}, "label": label,
             "undo": undo, "why_not": "" if undo else (why_not or "irreversible"), "done": False}
        d["next_id"] += 1
        d["entries"] = (d["entries"] + [e])[-MAX_ENTRIES:]
        return dict(e)


def last(since=None):
    """The newest action not undone yet (made at or after `since`, a time.time()), or None."""
    for e in reversed(entries()):
        if since is not None and e["ts"] < since:
            return None
        if not e["done"]:
            return e
    return None


def since(t):
    """Actions recorded at or after time t (time.time()), oldest first."""
    return [e for e in entries() if e["ts"] >= t]


def mark_done(eid):
    with _edit() as d:
        for e in d["entries"]:
            if e["id"] == eid:
                e["done"] = True
                return True
    return False


def clear():
    with _edit() as d:
        d["entries"] = []
