#!/usr/bin/env python3
"""
His project tracker (a second Google Sheet) as a read-only cache: the HUD's projects widget and
Orrin's project_status read ~/.cache/alchemos/projects.json, never the network.

The sheet id is in the keyring (orrin:google / projects_sheet, set by `alchemos-projects set-sheet ID`),
not in this repo. Only two raw tabs are read; the Dashboard tab is display formulas and is ignored:

  Projects!A1:Y     Project | Status | Priority | Progress | Next step | Target date | Days left | Category
                    | Size | … | Blockers (P) | … | Repo / link (R) | … | Last worked on (U)
                    | Manual progress (V) | … | _focus (Y, ignored)
  Milestones!A1:H   Project | Milestone | Status (Done / To do) | Due date | Days left | Completed on | …

Columns are found by their header text, so a moved column still reads right. The Sheets client for this
sheet (google_api.service("sheets_read")) can only send GET requests for this one spreadsheet id: there is
no write path here at all.

Cache (written atomically; a failed refresh keeps the last good data and only sets ok / error / tried):
  {"version": 1, "ok", "error", "fetched" (epoch of the last good read, 0 = never), "tried", "title",
   "url" (the sheet in a browser), "counts": {"in_progress", "on_hold", "done"},
   "projects": [every row, in-progress first by Priority then Last worked on], "active": [names, that order],
   "milestones": [...], "next_milestone": {...} | null}
  project: {"name", "status", "priority", "progress" (0..1 or null: Progress, else Manual progress), "next",
            "target" / "last" (ISO dates or null), "category", "blocker", "link" (http(s) only), "row"}
  milestone: {"project", "title", "status", "due" / "done" (ISO or null), "row"}
Days left and idle days are worked out by the reader from the dates, so an old cache stays correct.

CLI (alchemos-projects …): refresh [-q] | show | set-sheet ID | status [NAME]
The HUD (ProjectsFeed.qml) runs `refresh` every 15 min while docked and not in battery saver, and on demand.
"""
import json
import os
import re
import sys
import time
from datetime import date, datetime, timedelta
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "alchemos" / "projects.json"
RANGES = ["Projects!A1:Y", "Milestones!A1:H"]
EPOCH = date(1899, 12, 30)                      # Sheets' day 0
PRIORITY = {"high": 0, "medium": 1, "low": 2}
IDLE_DAYS = 14
STALE_S = 2 * 3600                              # project_status says "as of …" past this
SHEET_ID = re.compile(r"[A-Za-z0-9_-]{25,100}")
GENERIC = {"app", "the", "project", "development", "system", "tool", "tools", "desk"}

P_COLS = {"name": "project", "status": "status", "priority": "priority", "progress": "progress",
          "next": "next step", "target": "target date", "category": "category", "blocker": "blockers",
          "link": "repo / link", "last": "last worked on", "manual": "manual progress"}
M_COLS = {"project": "project", "title": "milestone", "status": "status", "due": "due date", "done": "completed on"}


# ── values ──
def to_date(v):
    """A Sheets cell (serial number, ISO text or a few spelled-out forms) → date, or None."""
    if isinstance(v, bool) or v in (None, ""):
        return None
    if isinstance(v, (int, float)):
        return EPOCH + timedelta(days=int(v)) if 1 < v < 200000 else None
    s = str(v).strip()
    for fmt in ("%Y-%m-%d", "%Y/%m/%d", "%m/%d/%Y", "%b %d, %Y", "%B %d, %Y", "%d %b %Y", "%d %B %Y"):
        try:
            return datetime.strptime(s, fmt).date()
        except ValueError:
            pass
    return None


def to_fraction(v):
    """0.5 / 50 / "50%" → 0.5; empty, errors (#DIV/0!) and nonsense → None."""
    if isinstance(v, bool) or v in (None, ""):
        return None
    if isinstance(v, str):
        m = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*(%?)\s*", v)
        if not m:
            return None
        v = float(m.group(1)) / (100 if m.group(2) else 1)
    v = float(v)
    if v > 1:
        v /= 100
    return max(0.0, min(1.0, v)) if 0 <= v <= 1 else None


def clean(v, n=300):
    return re.sub(r"\s+", " ", str(v if v is not None else "")).strip()[:n]


def safe_link(v):
    s = clean(v, 500)
    return s if re.match(r"https?://[^\s\"'<>]+$", s) else ""


def _table(values, cols):
    """Rows under a header row → dicts keyed by our names (columns matched by header prefix)."""
    if not values:
        return []
    head = [clean(h).lower() for h in values[0]]
    idx = {}
    for key, want in cols.items():
        for i, h in enumerate(head):
            if h == want or h.startswith(want):
                idx[key] = i
                break
    out = []
    for n, row in enumerate(values[1:], start=2):
        cell = {k: (row[i] if i < len(row) else "") for k, i in idx.items()}
        cell["row"] = n
        out.append(cell)
    return out


def parse(projects_values, milestone_values):
    """Raw tab values (UNFORMATTED_VALUE, header row first) → the cache body (without ok / fetched)."""
    projects = []
    for r in _table(projects_values, P_COLS):
        name = clean(r.get("name"), 80)
        if not name:
            continue
        progress = to_fraction(r.get("progress"))
        if progress is None:
            progress = to_fraction(r.get("manual"))
        target, last = to_date(r.get("target")), to_date(r.get("last"))
        projects.append({"name": name, "status": clean(r.get("status"), 40), "priority": clean(r.get("priority"), 20),
                         "progress": progress, "next": clean(r.get("next")), "target": target.isoformat() if target else None,
                         "category": clean(r.get("category"), 60), "blocker": clean(r.get("blocker"), 200),
                         "link": safe_link(r.get("link")), "last": last.isoformat() if last else None, "row": r["row"]})
    milestones = []
    for r in _table(milestone_values, M_COLS):
        title = clean(r.get("title"), 200)
        if not title:
            continue
        due, done = to_date(r.get("due")), to_date(r.get("done"))
        milestones.append({"project": clean(r.get("project"), 80), "title": title, "status": clean(r.get("status"), 20),
                           "due": due.isoformat() if due else None, "done": done.isoformat() if done else None, "row": r["row"]})

    def is_(p, status):
        return p["status"].lower() == status

    def order(p):
        return (PRIORITY.get(p["priority"].lower(), 3), -(date.fromisoformat(p["last"]).toordinal() if p["last"] else 0), p["row"])
    active = sorted((p for p in projects if is_(p, "in progress")), key=order)
    rest = [p for p in projects if not is_(p, "in progress")]
    return {"counts": {"in_progress": len(active), "on_hold": sum(is_(p, "on hold") for p in projects),
                       "done": sum(is_(p, "done") for p in projects)},
            "projects": active + rest, "active": [p["name"] for p in active],
            "milestones": milestones, "next_milestone": next_milestone(milestones, {p["name"].lower() for p in active})}


def is_todo(m):
    return m["status"].lower() in ("to do", "todo", "") and not m["done"]


def next_milestone(milestones, projects=None):
    """The next To-do milestone (of `projects`, lower-case names, when given): dated ones first, earliest
    first, then sheet order."""
    todo = [m for m in milestones if is_todo(m) and (projects is None or m["project"].lower() in projects)]
    todo.sort(key=lambda m: (0, m["due"], m["row"]) if m["due"] else (1, "", m["row"]))
    return todo[0] if todo else None


# ── cache ──
def sheet_id():
    import google_api as G
    return G.projects_id()


def url(sid):
    return f"https://docs.google.com/spreadsheets/d/{sid}/edit" if sid else ""


def load(path=None):
    try:
        return json.loads(Path(path or CACHE).read_text())
    except (OSError, ValueError):
        return None


def _save(data, path=None):
    p = Path(path or CACHE)
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=1))
    os.replace(tmp, p)


def fetch(sid):
    """Both tabs from Google (read-only client) → (title, projects values, milestone values)."""
    import google_api as G
    svc = G.service("sheets_read")
    got = G.call("sheets", svc.spreadsheets().values().batchGet(
        spreadsheetId=sid, ranges=RANGES, valueRenderOption="UNFORMATTED_VALUE", dateTimeRenderOption="SERIAL_NUMBER"))
    vr = got.get("valueRanges") or []
    meta = G.call("sheets", svc.spreadsheets().get(spreadsheetId=sid, fields="properties.title"))
    return (meta.get("properties") or {}).get("title", ""), *(v.get("values") or [] for v in (vr + [{}, {}])[:2])


def refresh(path=None, fetcher=None, sid=None):
    """Read the sheet into the cache. On failure the last good data stays; → the cache dict."""
    old = load(path) or {}
    now = time.time()
    sid = sid if sid is not None else sheet_id()
    try:
        if not sid:
            raise RuntimeError("no project sheet set (alchemos-projects set-sheet ID)")
        title, pv, mv = (fetcher or fetch)(sid)
        if not pv:
            raise RuntimeError("the Projects tab came back empty")
        data = dict(parse(pv, mv), version=1, ok=True, error="", fetched=now, tried=now, title=title, url=url(sid))
    except Exception as e:
        detail = getattr(e, "detail", "") or f"{type(e).__name__}: {e}"
        data = dict(old or {"version": 1, "fetched": 0, "counts": {"in_progress": 0, "on_hold": 0, "done": 0},
                            "projects": [], "active": [], "milestones": [], "next_milestone": None, "title": ""},
                    ok=False, error=str(detail)[:200], tried=now, url=url(sid) or old.get("url", ""))
    _save(data, path)
    return data


# ── names and spoken status (project_status) ──
def _norm(s):
    return " ".join(re.sub(r"[^a-z0-9]+", " ", (s or "").lower()).split())


def _keys(name):
    n = _norm(name)
    keys = {n, n.replace(" ", "")}
    words = [w for w in n.split() if w not in GENERIC]
    if len(words) >= 2:
        keys.add(" ".join(words[:2]))
    keys |= {w for w in words if len(w) >= 5}
    return keys


def match_name(text, names):
    """The project named in text (fuzzy, Whisper spellings: "orin" → Orrin), or None."""
    from rapidfuzz import fuzz
    words = _norm(text).split()
    spans = {" ".join(words[i:j]) for i in range(len(words)) for j in range(i + 1, min(len(words), i + 4) + 1)}
    spans |= {s.replace(" ", "") for s in spans}
    best, best_s = None, 0.0
    for name in names:
        for k in _keys(name):
            for s in spans:
                score = fuzz.ratio(s, k)
                if score >= 85 and score > best_s:
                    best, best_s = name, score
    return best


def _pct(p):
    return f"{round(p['progress'] * 100)} percent" if p.get("progress") is not None else "no progress figure"


def _days(iso, today):
    return (date.fromisoformat(iso) - today).days if iso else None


def _first_sentence(s, n=140):
    s = re.split(r"(?<=[.;!?])\s|\s[–—-]\s|\s\(", s or "", maxsplit=1)[0].strip().rstrip(".")
    return s if len(s) <= n else s[:n].rsplit(" ", 1)[0] + "…"


def _list(items):
    return items[0] if len(items) == 1 else ", ".join(items[:-1]) + " and " + items[-1]


def status(name="", data=None, today=None, now=None):
    """Spoken answer from the cache → {"ok", "say", "project"?}."""
    data = data if data is not None else load()
    today = today or date.today()
    now = now or time.time()
    if not data or not data.get("projects"):
        why = (data or {}).get("error")
        return {"ok": False, "error": why or "no cache yet",
                "say": "I haven't been able to read your project tracker yet, sir." if why else
                       "I haven't read your project tracker yet, sir."}
    stale = ""
    if data.get("fetched") and now - data["fetched"] > STALE_S:
        d = datetime.fromtimestamp(data["fetched"]).date()
        stale = f" That's as of {'yesterday' if (today - d).days == 1 else 'earlier today' if d == today else d.strftime('%A %B %-d')}."
    projects = data["projects"]
    if name:
        hit = match_name(name, [p["name"] for p in projects])
        p = next((x for x in projects if x["name"] == hit), None)
        if not p:
            return {"ok": True, "say": f"I don't see a project called {name} in your tracker, sir."
                                      + (f" In progress: {_list(data.get('active') or [])}." if data.get("active") else "")}
        parts = [f"{p['name']} is {p['status'].lower() or 'untracked'}, at {_pct(p)}."]
        if p["next"]:
            parts.append(f"Next step: {_first_sentence(p['next'])}.")
        m = next_milestone(data.get("milestones") or [], {p["name"].lower()})
        if m:
            dd = _days(m["due"], today)
            parts.append(f"Next milestone: {m['title']}" + (f", due in {dd} days." if dd and dd > 0 else
                                                            ", due today." if dd == 0 else
                                                            f", {-dd} days overdue." if dd is not None else "."))
        dl = _days(p["target"], today)
        if dl is not None:
            parts.append(f"{dl} days to the target date." if dl >= 0 else f"{-dl} days past the target date.")
        if p["blocker"]:
            parts.append(f"Blocked: {_first_sentence(p['blocker'], 100)}.")
        idle = -_days(p["last"], today) if p["last"] else None
        if idle is not None and idle >= IDLE_DAYS and p["status"].lower() == "in progress":
            parts.append(f"You haven't touched it in {idle} days.")
        return {"ok": True, "project": p["name"], "say": " ".join(parts) + stale}
    active = [p for p in projects if p["status"].lower() == "in progress"]
    if not active:
        return {"ok": True, "say": "Nothing's in progress on your tracker, sir." + stale}
    n = len(active)
    head = f"{'One project' if n == 1 else f'{n} projects'} in progress, sir: "
    body = _list([f"{p['name']} at {round(p['progress'] * 100)} percent" if p.get("progress") is not None else p["name"]
                  for p in active])
    m = data.get("next_milestone")
    tail = f". Next milestone: {m['title']}, for {m['project']}." if m else "."
    return {"ok": True, "say": head + body + tail + stale}


# ── CLI ──
def _show(data):
    if not data:
        print("no cache yet (alchemos-projects refresh)")
        return
    age = time.time() - data["fetched"] if data.get("fetched") else None
    print(f"{data.get('title') or 'project sheet'}: {'ok' if data.get('ok') else 'STALE: ' + data.get('error', '')}"
          + (f", read {int(age // 60)} min ago" if age is not None else ", never read"))
    c = data.get("counts") or {}
    print(f"in progress {c.get('in_progress', 0)} · on hold {c.get('on_hold', 0)} · done {c.get('done', 0)}")
    for p in data.get("projects") or []:
        if p["status"].lower() != "in progress":
            continue
        pr = f"{round(p['progress'] * 100):3d}%" if p["progress"] is not None else "  —"
        print(f"  {pr}  {p['name']:<24} {p['priority'] or '-':<6} last {p['last'] or '-'}  {'BLOCKED ' if p['blocker'] else ''}"
              f"{p['next'][:60]}")
    m = data.get("next_milestone")
    if m:
        print(f"next milestone: {m['project']}: {m['title']}" + (f" (due {m['due']})" if m["due"] else ""))


def main(argv):
    cmd = argv[0] if argv else "show"
    if cmd == "refresh":
        d = refresh()
        if "-q" not in argv:
            _show(d)
        return 0 if d.get("ok") else 1
    if cmd == "show":
        _show(load())
        return 0
    if cmd == "status":
        print(status(" ".join(argv[1:]))["say"])
        return 0
    if cmd == "set-sheet" and len(argv) == 2:
        sid = argv[1]
        m = re.search(r"/spreadsheets/d/([A-Za-z0-9_-]+)", sid)
        sid = m.group(1) if m else sid
        if not SHEET_ID.fullmatch(sid):
            print("that doesn't look like a Google Sheets id")
            return 2
        import google_api as G
        G.secrets.store("google", "projects_sheet", sid)
        d = refresh(sid=sid)
        _show(d)
        return 0 if d.get("ok") else 1
    print(__doc__.split("CLI")[1].strip().splitlines()[0])
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
