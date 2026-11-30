-- ── Keybinds ─────────────────────────────────
-- New binds go here (e.g. the planned Super + D Peek), one hl.bind per line.
local terminal = "kitty"
local files    = "dolphin"
local browser  = "zen-browser"
local menu     = "fuzzel"   -- old plain launcher, still on Super + Shift + R

local mod  = "SUPER"
local exec = hl.dsp.exec_cmd
local function bind(keys, dsp, opts) hl.bind(mod .. " + " .. keys, dsp, opts) end

bind("Return", exec(terminal))
bind("Space",  exec("qs ipc call launcher toggle"))   -- molecule launcher
bind("R",      exec("qs ipc call search toggle"))     -- app search
bind("C",      exec("qs ipc call control toggle"))    -- control center
bind("comma",  exec("qs ipc call settings toggle"))   -- settings
bind("P",      exec("qs ipc call settings display"))  -- Settings → Display
bind("M",      exec("~/.config/hypr/alchemos-music.sh")) -- show/hide Spotify (relaunches if closed)
bind("SHIFT + R", exec(menu))
bind("E",      exec(files))
bind("B",      exec(browser))
bind("Q",      hl.dsp.window.close())
bind("SHIFT + Q", exec("alchemos-quit"))              -- fully quit the focused app (steam -shutdown; else TERM → KILL after 3 s)
bind("F",      hl.dsp.window.fullscreen({ mode = "fullscreen" }))
bind("V",      hl.dsp.window.float({ action = "toggle" }))
bind("SHIFT + V", exec("qs ipc call roles cycle"))    -- what this screen's HUD shows: AUTO → CLOCK → STATS → MUSIC → NONE
bind("SHIFT + K", exec("qs ipc call skin swap"))      -- the other skin (AlchemOS ⇄ legacy); nothing until legacy's first unlock
bind("L",      exec("qs ipc call alchemos lock || ~/.config/hypr/alchemos-lock.sh"))
bind("Tab",    exec("qs ipc call overview toggle"))
bind("Escape", exec("qs ipc call alchemos menu"))
bind("J",      exec("qs ipc call orrinapp toggle"))  -- ORRIN console (conversations, typed requests, tasks)
-- Kill switch: Orrin lets go of any window it's working (orrin/core/control.py checks this flag before
-- every input event). Plain shell, so it works even if Python or the HUD is stuck.
bind("SHIFT + Escape", exec("touch \"$XDG_RUNTIME_DIR/orrin-control-stop\"; qs ipc call orrincontrol stop"))
bind("SHIFT + M", hl.dsp.exit())
-- Screenshots (quickshell/Shot.qml → ~/.local/bin/alchemos-shot): saved to ~/Pictures/Screenshots + copied.
-- Through the HUD so its overlays step out of the shot; straight to alchemos-shot if the HUD is down.
hl.bind("Print",         exec("qs ipc call shot region || alchemos-shot region"))    -- drag a box, or click a window / screen
hl.bind("SHIFT + Print", exec("qs ipc call shot screen || alchemos-shot screen"))    -- the monitor you're on
bind("SHIFT + S",        exec("qs ipc call shot annotate || alchemos-shot annotate")) -- region, then mark it up in satty
-- Peek: hide / bring back every window on this workspace (alchemos/peek.lua). Loaded on its
-- own, so a mistake in it costs only this bind.
local peekOk, peek = pcall(require, "alchemos.peek")
if peekOk then bind("D", peek.toggle) end

-- Move focus / windows with arrows
for _, dir in ipairs({ "left", "right", "up", "down" }) do
    bind(dir,             hl.dsp.focus({ direction = dir }))
    bind("SHIFT + " .. dir, hl.dsp.window.move({ direction = dir }))
end

-- Workspaces 1–9 (go to / send window to)
for ws = 1, 9 do
    bind(tostring(ws),           hl.dsp.focus({ workspace = ws }))
    bind("SHIFT + " .. ws,       hl.dsp.window.move({ workspace = ws, follow = true }))
end
-- Workspace 10: the iPad screen's own (alchemos-ipad)
bind("0",         hl.dsp.focus({ workspace = 10 }))
bind("SHIFT + 0", hl.dsp.window.move({ workspace = 10, follow = true }))

-- Numpad → workspaces, no modifier: KP1–KP9 = 1–9, KP0 = 10 (iPad); Shift + key sends the window
-- there, like Super + Shift + number. Bound by keycode, so NumLock on or off is the same key.
-- The numpad's / * - + Enter . stay unbound. The binds are live-switchable (set_enabled, no reload):
--   pref    Settings → SYSTEM → NUMPAD WORKSPACES (cfg.numpadWorkspaces; Numpad.qml pushes changes,
--           `qs ipc call binds numpad on|off|status`)
--   combat  paused while combat mode / the ATHANOR is lit (~/.local/bin/alchemos-game pushes it),
--           because some games use the numpad
-- Both go through `hyprctl eval 'alchemos_numpad.set("pref"|"combat", bool)'`; a reload rereads them
-- from settings.json and the alchemos-game state file, so it never brings the binds back by mistake.
do
    local function slurp(path)
        local f = path and io.open(path, "r")
        if not f then return "" end
        local s = f:read("a") or ""
        f:close()
        return s
    end
    local home    = os.getenv("HOME") or ""
    local runtime = os.getenv("XDG_RUNTIME_DIR") or ""
    local np = {
        pref   = not slurp(home .. "/.config/quickshell/settings.json"):find('"numpadWorkspaces"%s*:%s*false'),
        combat = slurp(runtime .. "/alchemos-game/state.json"):find('"active"%s*:%s*true') ~= nil,
        binds  = {},
    }
    function np.on() return np.pref and not np.combat end
    function np.apply()
        local on = np.on()
        for _, b in ipairs(np.binds) do b:set_enabled(on) end
        return on
    end
    function np.set(what, value)
        if what == "pref" or what == "combat" then np[what] = value and true or false end
        return np.apply()
    end
    -- keycode → workspace (xkb evdev: KP7 79 KP8 80 KP9 81 · KP4 83 KP5 84 KP6 85 · KP1 87 KP2 88 KP3 89 · KP0 90)
    local pad = { [87] = 1, [88] = 2, [89] = 3, [83] = 4, [84] = 5, [85] = 6, [79] = 7, [80] = 8, [81] = 9, [90] = 10 }
    for code, ws in pairs(pad) do
        local key = "code:" .. code
        table.insert(np.binds, hl.bind(key,              hl.dsp.focus({ workspace = ws })))
        table.insert(np.binds, hl.bind("SHIFT + " .. key, hl.dsp.window.move({ workspace = ws, follow = true })))
    end
    np.apply()
    alchemos_numpad = np
end

-- Mouse: Super + drag to move/resize. 0.56 ignores `mouse` (drag() / resize() wait for the
-- button release themselves); newer Hyprland needs it, so it stays.
bind("mouse:272", hl.dsp.window.drag(),   { mouse = true })
bind("mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Volume, brightness, media keys (work on the lock screen too)
local held   = { locked = true, repeating = true }
local locked = { locked = true }
hl.bind("XF86AudioRaiseVolume",  exec("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), held)
hl.bind("XF86AudioLowerVolume",  exec("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), held)
hl.bind("XF86AudioMute",         exec("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), held)
hl.bind("XF86MonBrightnessUp",   exec("brightnessctl -q set 5%+ && qs ipc call osd brightness"), held)
hl.bind("XF86MonBrightnessDown", exec("brightnessctl -q set 5%- && qs ipc call osd brightness"), held)
hl.bind("XF86AudioPlay", exec("playerctl play-pause"), locked)
hl.bind("XF86AudioNext", exec("playerctl next"), locked)
hl.bind("XF86AudioPrev", exec("playerctl previous"), locked)
hl.bind("XF86PowerOff",  exec("qs ipc call alchemos menu"), locked)

-- Lid: closing it (laptop only) locks + turns the screen off; opening turns it back on
hl.bind("switch:on:Lid Switch",  exec("~/.config/hypr/lid.sh"), locked)
hl.bind("switch:off:Lid Switch", exec("~/.config/hypr/alchemos-dpms.sh on"), locked)
