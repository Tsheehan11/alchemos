#!/usr/bin/env python3
"""The project tracker cache (mcp/projects.py), without the network: the tab parser (header lookup,
progress fallback, dates, links), in-progress ordering, the next milestone, the cache keeping its last
good data on a failed refresh, the read-only Sheets guard, name matching, the spoken status, and the
project_status tool + router slot.
Run: python tests/test_projects.py"""
import json
import os
import sys
import tempfile
from datetime import date
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT]
TMP = Path(tempfile.mkdtemp())
os.environ["ORRIN_DB"] = str(TMP / "orrin.db")
import google_api as G  # noqa: E402
import projects as P  # noqa: E402

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


TODAY = date(2026, 3, 20)
S = lambda d: (d - P.EPOCH).days                                    # date → Sheets serial

HEAD = ["Project", "Status", "Priority", "Progress", "Next step", "Target date", "Days left", "Category", "Size",
        "What it is", "Why", "MVP", "Stretch", "Out", "Done when", "Blockers", "Tech", "Repo / link", "Start date",
        "Hours", "Last worked on", "Manual progress (if no milestones)", "Resume?", "Notes", "_focus"]


def row(name, status, priority="", progress="", nxt="", target="", blocker="", link="", last="", manual=""):
    r = [""] * 25
    r[0], r[1], r[2], r[3], r[4], r[5] = name, status, priority, progress, nxt, target
    r[15], r[17], r[20], r[21], r[24] = blocker, link, last, manual, 4000
    return r


PROJECTS = [HEAD,
            row("Desk shell", "In progress", "", 0.5, "Add screenshots (desk, launcher). Then the README.",
                link="https://example.com/desk", last=S(date(2026, 3, 18))),
            row("Voice helper", "In progress", "High", 0.25, "Phase 2: calendar writes", target=S(date(2026, 4, 1)),
                link="javascript:alert(1)", last=S(date(2026, 3, 1))),
            row("Sports app", "In progress", "", "#DIV/0!", "Split the modules", manual=0.3,
                blocker="Waiting on the API key", last=S(date(2026, 3, 19))),
            row("Old clock", "Done", "Low", 1, last=S(date(2026, 1, 2))),
            row("Vision thing", "On hold", "", "20%"),
            row("Game", "Idea"),
            ["", "", ""]]
MILES = [["Project", "Milestone", "Status", "Due date", "Days left", "Completed on", "Notes", "_key"],
         ["Desk shell", "Bootstrap script", "To do"],
         ["Desk shell", "Release", "Done", "", "", S(date(2026, 3, 1))],
         ["Voice helper", "Calendar writes", "To do", S(date(2026, 3, 30))],
         ["Vision thing", "Film clips", "To do", S(date(2026, 3, 22))],
         ["Sports app", "Offline mode", "To do"]]

# ── parser ──
d = P.parse(PROJECTS, MILES)
check("counts", d["counts"], {"in_progress": 3, "on_hold": 1, "done": 1})
check("in progress order: priority first, then last worked on", d["active"], ["Voice helper", "Sports app", "Desk shell"])
check("non-active rows follow", [p["name"] for p in d["projects"][3:]], ["Old clock", "Vision thing", "Game"])
by = {p["name"]: p for p in d["projects"]}
check("progress fraction", by["Desk shell"]["progress"], 0.5)
check("progress error → manual progress", by["Sports app"]["progress"], 0.3)
check("progress text percent", by["Vision thing"]["progress"], 0.2)
check("no progress at all", by["Game"]["progress"], None)
check("target date ISO", by["Voice helper"]["target"], "2026-04-01")
check("last worked ISO", by["Desk shell"]["last"], "2026-03-18")
check("blocker kept", by["Sports app"]["blocker"], "Waiting on the API key")
check("http link kept", by["Desk shell"]["link"], "https://example.com/desk")
check("non-http link dropped", by["Voice helper"]["link"], "")
check("blank row skipped", len(d["projects"]), 6)
check("next milestone: dated, in-progress projects only (on-hold one skipped)",
      (d["next_milestone"]["project"], d["next_milestone"]["title"]), ("Voice helper", "Calendar writes"))
check("undated milestones in sheet order",
      P.next_milestone([m for m in d["milestones"] if not m["due"]])["title"], "Bootstrap script")
check("done milestone never next", P.next_milestone([m for m in d["milestones"] if m["status"] == "Done"]), None)
moved = [HEAD[:3] + ["Next step", "Progress"]] + [["A", "In progress", "", "go", 0.4]]
check("columns found by header, not position", P.parse(moved, [])["projects"][0]["progress"], 0.4)
check("date forms", [P.to_date(x) for x in (S(date(2026, 1, 5)), "2026-01-05", "Jan 5, 2026", "soon", True)],
      [date(2026, 1, 5)] * 3 + [None, None])
check("fraction forms", [P.to_fraction(x) for x in (0.5, 50, "50%", "x", "", 150)], [0.5, 0.5, 0.5, None, None, None])

# ── cache: refresh keeps the last good data on failure ──
cache = TMP / "projects.json"
good = P.refresh(path=cache, sid="SID", fetcher=lambda sid: ("Tracker", PROJECTS, MILES))
check("good refresh", (good["ok"], good["title"], good["url"].endswith("/d/SID/edit")), (True, "Tracker", True))


def boom(sid):
    raise G.GoogleError("http", "no network", "offline")


bad = P.refresh(path=cache, sid="SID", fetcher=boom)
check("failed refresh: marked stale", (bad["ok"], bad["error"]), (False, "offline"))
check("failed refresh: data kept", (bad["active"], bad["fetched"]), (good["active"], good["fetched"]))
check("failed refresh: on disk too", json.loads(cache.read_text())["active"], good["active"])
fresh = P.refresh(path=TMP / "none.json", sid="", fetcher=boom)
check("no sheet set, no cache: empty + error", (fresh["ok"], fresh["projects"], "set-sheet" in fresh["error"]), (False, [], True))
empty = P.refresh(path=TMP / "e.json", sid="SID", fetcher=lambda sid: ("T", [], []))
check("empty Projects tab is a failure", empty["ok"], False)

# ── the read-only guard ──
guard = G.read_guard("SID")
for uri, method, allowed in [("https://sheets.googleapis.com/v4/spreadsheets/SID/values:batchGet?alt=json", "GET", True),
                             ("https://sheets.googleapis.com/v4/spreadsheets/SID?fields=x", "GET", True),
                             ("https://sheets.googleapis.com/v4/spreadsheets/SID/values/A1?alt=json", "PUT", False),
                             ("https://sheets.googleapis.com/v4/spreadsheets/SID:batchUpdate?alt=json", "POST", False),
                             ("https://sheets.googleapis.com/v4/spreadsheets/SID/values:batchClear", "POST", False),
                             ("https://sheets.googleapis.com/v4/spreadsheets/OTHER/values:batchGet", "GET", False),
                             ("https://sheets.googleapis.com/v4/spreadsheets/SIDX/values:batchGet", "GET", False),
                             ("https://sheets.googleapis.com/v4/spreadsheets?alt=json", "POST", False)]:
    try:
        guard(None, None, uri, method=method)
        got = True
    except G.GoogleError as e:
        got = False if e.kind == "forbidden" else e.kind
    check(f"read guard {method} {uri.split('spreadsheets')[1][:24]}", got, allowed)
try:
    G.read_guard(None)(None, None, "https://sheets.googleapis.com/v4/spreadsheets/SID", method="GET")
    check("read guard with no id refuses", True, False)
except G.GoogleError as e:
    check("read guard with no id refuses", e.kind, "forbidden")
store = {("google", "token"): "x"}
G.secrets.get = lambda s, a: store.get((s, a))
try:
    G.service("sheets_read")
    check("sheets_read without a sheet id", "built", "not_configured")
except G.GoogleError as e:
    check("sheets_read without a sheet id", e.kind, "not_configured")
except Exception as e:                                     # credentials() may object first: also no client
    check("sheets_read without a sheet id: no client", isinstance(e, Exception), True)

# ── names ──
names = [p["name"] for p in d["projects"]]
for text, want in [("what's next on desk shell", "Desk shell"), ("how far along is the voice helper", "Voice helper"),
                   ("how is the sports app doing", "Sports app"), ("what about vision", "Vision thing"),
                   ("deskshell progress", "Desk shell"), ("how's the weather", None)]:
    check(f"match {text!r}", P.match_name(text, names), want)
check("whisper spelling", P.match_name("what's next on orin", ["Orrin", "AlchemOS"]), "Orrin")
check("whisper spelling 2", P.match_name("how far along is alchemos", ["Orrin", "AlchemOS"]), "AlchemOS")

# ── spoken status ──
now = good["fetched"]
s = P.status("", data=good, today=TODAY, now=now)["say"]
check("summary", s, "3 projects in progress, sir: Voice helper at 25 percent, Sports app at 30 percent and Desk shell "
                    "at 50 percent. Next milestone: Calendar writes, for Voice helper.")
s = P.status("voice helper", data=good, today=TODAY, now=now)["say"]
check("named: progress, next step, milestone, target, idle",
      s, "Voice helper is in progress, at 25 percent. Next step: Phase 2: calendar writes. Next milestone: Calendar writes, "
         "due in 10 days. 12 days to the target date. You haven't touched it in 19 days.")
s = P.status("desk shell", data=good, today=TODAY, now=now)["say"]
check("named: first sentence of the next step", s.split(". Next milestone")[0],
      "Desk shell is in progress, at 50 percent. Next step: Add screenshots")
s = P.status("sports app", data=good, today=TODAY, now=now)["say"]
check("named: blocker", "Blocked: Waiting on the API key." in s, True)
check("unknown project", P.status("rocket", data=good, today=TODAY, now=now)["say"].startswith("I don't see a project called rocket"), True)
from datetime import datetime  # noqa: E402
day = datetime.fromtimestamp(now).date()
check("stale data says so", P.status("", data=dict(good, fetched=now - 5 * 3600), today=day, now=now)["say"]
      .endswith(("as of earlier today.", "as of yesterday.")), True)
check("fresh data says nothing", P.status("", data=good, today=day, now=now + 60)["say"].endswith("Voice helper."), True)
check("no cache", P.status("", data={}, today=TODAY)["ok"], False)

# ── the tool and the router slot read the same cache ──
P.CACHE = cache
import alchemos_actions as A  # noqa: E402
r = A.project_status("sports app")
check("tool result", (r["ok"], r.get("project")), (True, "Sports app"))
check("tool is a read: no confirmation", A.confirmation_prompt("project_status", {"name": "x"}), None)
check("tool label", A.tool_label("project_status", {"name": "sports app"}), "PROJECTS → SPORTS APP")
from core import router_local as R  # noqa: E402
check("slot: a project in the sentence", R.slot_project("how far along is the sports app"), "Sports app")
check("slot: none named", R.slot_project("how are my projects going"), "")
check("widget type known", "projects" in A.WIDGET_TYPES and A.WIDGET_ALIASES.get("project tracker"), "projects")
check("tracker still means the due widget", A.WIDGET_ALIASES.get("tracker"), "due")

# ── the fast path: a project by name, only when it's a project in the cache ──
from core import fastpath as F  # noqa: E402
for text, want in [("What's next on desk shell?", "Desk shell"), ("how far along is the voice helper", "Voice helper"),
                   ("how's the sports app coming along", "Sports app"), ("what's next on spotify", None),
                   ("how far along is the download", None), ("what's next", None)]:
    r = F.match(text)
    got = r[0]["args"].get("name") if r and r[0]["tool"] == "project_status" else None
    check(f"fast path {text!r}", got, want)
A.widget_showing = lambda target: False                # no live HUD in the test: nothing is up
for text, kind in [("put projects on monitor 2", "widget_add"), ("show the projects widget", "widget_add"),
                   ("remove the projects widget", "widget_remove"), ("put the tracker widget on monitor 2", "widget_add")]:
    r = F.match(text)
    check(f"widget {text!r}", (r[0]["tool"], r[0]["args"].get("type") or r[0]["args"].get("target")),
          (kind, "due" if "tracker" in text else "projects"))

print(f"\n{'FAILED: ' + ', '.join(FAILS) if FAILS else 'all project tests passed'}")
sys.exit(1 if FAILS else 0)
