"""A fake desktop for the undo / correction suites: the commands alchemos_actions runs (theme, volume, workspace,
lights, screen roles, a widget, playerctl, the downloads sorter) answered from a dict, so nothing real changes.
install(A) points A._run at it; S is the state, RAN the commands in order."""
import json

S = {"preset": "IRON", "vol": 0.40, "muted": False, "ws": 4, "roles": {"eDP-1": "auto", "DP-7": "auto"},
     "govee": {"mode": "auto", "level": 0.51}, "widget": {"id": "clock7", "screen": "diag", "shown_on": "DP-7",
                                                          "position": "custom", "x": 0.2, "y": 0.3, "pinned": False, "scale": 1},
     "track": 5}
RAN = []


def fake_run(cmd, timeout=6):
    RAN.append(list(cmd))
    c = " ".join(map(str, cmd))
    if c.startswith("qs ipc call theme get preset"):
        return 0, json.dumps(S["preset"]), ""
    if c.startswith("qs ipc call theme preset "):
        S["preset"] = cmd[-1]
        return 0, "ok", ""
    if c == "qs ipc call roles get":
        return 0, json.dumps({"ok": True, "screens": [{"name": n, "pick": p} for n, p in S["roles"].items()]}), ""
    if c.startswith("qs ipc call roles set "):
        name, pick = cmd[-2], cmd[-1]
        names = list(S["roles"]) if name in ("", "-") else [n for n in S["roles"] if n == name or name == "laptop" and n == "eDP-1"]
        for n in names:
            S["roles"][n] = pick
        return 0, json.dumps({"ok": True, "set": [{"name": n} for n in names]}), ""
    if c == "qs ipc call widgets list":
        return 0, json.dumps({"ok": True, "docked": True, "current": "diag", "widgets": [dict(S["widget"], type="clock")]}), ""
    if c.startswith("qs ipc call widgets move "):
        _, _, _, _, _, wid, where, x, y = cmd
        w = S["widget"]
        if x not in ("-",) and y not in ("-",):
            w.update(x=float(x), y=float(y), position="custom")
        elif x != "-":
            w.update(x=None, y=None, position=x)
        w["shown_on"] = {"main": "DP-8", "diag": "DP-7"}.get(where, where)
        return 0, json.dumps({"ok": True, "id": wid}), ""
    if c.startswith("qs ipc call widgets "):
        return 0, json.dumps({"ok": True}), ""
    if c.startswith("qs ipc call "):
        return 0, "ok", ""
    if c.startswith("wpctl get-volume"):
        return 0, f"Volume: {S['vol']:.2f}" + (" [MUTED]" if S["muted"] else ""), ""
    if c.startswith("wpctl set-volume"):
        v = cmd[-1]
        S["vol"] = round(S["vol"] + (0.1 if v.endswith("+") else -0.1 if v.endswith("-") else 0) if v[-1] in "+-"
                         else float(v), 2)
        return 0, "", ""
    if c.startswith("wpctl set-mute"):
        S["muted"] = cmd[-1] == "1"
        return 0, "", ""
    if c == "hyprctl activeworkspace -j":
        return 0, json.dumps({"id": S["ws"]}), ""
    if c.startswith("hyprctl dispatch hl.dsp.focus({ workspace = "):
        S["ws"] = int(c.split("workspace = ")[1].split()[0])
        return 0, "ok", ""
    if c.startswith("hyprctl"):
        return 0, "ok", ""
    if c == "alchemos-govee status":
        return 0, json.dumps(S["govee"]), ""
    if c.startswith("alchemos-govee mode "):
        S["govee"]["mode"] = cmd[-1]
        return 0, "", ""
    if c.startswith("alchemos-govee level "):
        S["govee"]["level"] = float(cmd[-1])
        return 0, "", ""
    if c in ("playerctl next", "playerctl previous"):
        S["track"] += 1 if c.endswith("next") else -1
        return 0, "", ""
    if c.startswith("alchemos-sort run"):
        return 0, json.dumps({"ok": True, "actions": [{"op": "move"}, {"op": "move"}]}), ""
    if c.startswith("alchemos-sort undo"):
        return 0, json.dumps({"ok": True, "restored": 2}), ""
    return 0, "", ""




def install(A):
    A._run = fake_run
    A.theme_presets = lambda: ["AURUM", "ARGENT", "IRON", "VERDIGRIS", "MERCURY", "LEAD"]
    A.set_dry_run(False)
