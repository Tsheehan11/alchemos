-- ── Monitors ─────────────────────────────────
-- Matched by model + serial number, so it doesn't matter which USB-C port
-- names the dock hands out (DP-5, DP-7, …).
-- If left and middle are ever backwards: swap the two serials below.
--
-- Another machine's screens go in monitors.local.lua next to this file (untracked; alchemos-install
-- writes it, `alchemos-install --only monitors` redoes it). It returns
--   { monitors = { { output = "desc:…", mode = "2560x1440@144", position = "0x0", scale = 1,
--                    workspaces = { 1, 2, 3 } }, … } }
-- and replaces the desk block below. Loaded with loadfile, so Hyprland doesn't watch it (like
-- display-profile.lua); missing, broken or empty = the desk block, exactly as before.
local localChunk = loadfile(os.getenv("HOME") .. "/.config/hypr/alchemos/monitors.local.lua")
local okLocal, localCfg = pcall(localChunk or function() return nil end)
local localMons = okLocal and type(localCfg) == "table" and type(localCfg.monitors) == "table"
    and #localCfg.monitors > 0 and localCfg.monitors or nil

if localMons then
    for _, m in ipairs(localMons) do
        if type(m) == "table" and type(m.output) == "string" and m.output ~= "" then
            pcall(hl.monitor, { output = m.output, mode = m.mode or "preferred",
                                position = m.position or "auto", scale = m.scale or 1 })
            for i, ws in ipairs(type(m.workspaces) == "table" and m.workspaces or {}) do
                pcall(hl.workspace_rule, { workspace = tostring(ws), monitor = m.output, default = (i == 1) or nil })
            end
        end
    end
    -- Any other screen (projector, TV): auto-place to the right
    hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
else
local leftMon = "desc:Acer Technologies MGB270U P2 16220214A4B00"
local midMon  = "desc:Acer Technologies MGB270U P2 1622022294B00"

hl.monitor({ output = leftMon, mode = "2560x1440@144", position = "0x0",      scale = 1 })
hl.monitor({ output = midMon,  mode = "2560x1440@144", position = "2560x0",   scale = 1 })
hl.monitor({ output = "eDP-1", mode = "1920x1200@60",  position = "5120x120", scale = 1 })
-- Any other screen (projector, TV): auto-place to the right
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

-- Workspaces: 1–3 left, 4–6 middle, 7–9 laptop (when docked).
-- Laptop only, the HUD (Roles.qml) keeps 1–5 on the laptop screen.
local homes = { [leftMon] = { 1, 2, 3 }, [midMon] = { 4, 5, 6 }, ["eDP-1"] = { 7, 8, 9 } }
for mon, list in pairs(homes) do
    for i, ws in ipairs(list) do
        hl.workspace_rule({ workspace = tostring(ws), monitor = mon, default = (i == 1) or nil })
    end
end
end   -- the desk block

-- ── Display profile (Settings → Display) ─────
-- The HUD (Profiles.qml) writes the active profile's arrangement to display-profile.lua
-- next to this file: `return { { output = …, mode = …, … }, … }`. Applied last, so its
-- rules win. Loaded with loadfile, so Hyprland doesn't watch it: the HUD decides when to
-- reload (with its reload-loop guard). A missing or broken file just leaves the rules above.
local path = os.getenv("HOME") .. "/.config/hypr/alchemos/display-profile.lua"
local chunk = loadfile(path)
local ok, rules = pcall(chunk or function() return {} end)
if ok and type(rules) == "table" then
    for _, rule in ipairs(rules) do
        if type(rule) == "table" then pcall(hl.monitor, rule) end
    end
end

-- ── iPad screen (alchemos-ipad) ──────────────
-- While the iPad screen is on there's a headless output named IPAD (Sunshine streams it to
-- Moonlight on the iPad), right of the rightmost screen. Workspace 10 (Super + 0) is its own.
-- Its mode (full / battery saver) and the Sunshine touch / pen devices pinned to it come from
-- $XDG_RUNTIME_DIR/alchemos-ipad/monitor.lua, written by alchemos-ipad, so a reload keeps them.
-- It isn't part of any display profile.
-- Workspace 10's rule keeps its handle in the Lua global alchemos_ws10: alchemos-ipad switches it off
-- while Moonlight is disconnected (IPAD's workspaces parked on a screen you can see), so Super + 0
-- opens 10 there instead of on the invisible IPAD, and on again when it reconnects.
alchemos_ws10 = hl.workspace_rule({ workspace = "10", monitor = "IPAD", default = true })
local runtime = os.getenv("XDG_RUNTIME_DIR")
local ipadChunk = runtime and loadfile(runtime .. "/alchemos-ipad/monitor.lua")
local okIpad, ipad = pcall(ipadChunk or function() return nil end)
if okIpad and type(ipad) == "table" then
    if type(ipad.monitor) == "table" then pcall(hl.monitor, ipad.monitor) end
    for _, dev in ipairs(type(ipad.devices) == "table" and ipad.devices or {}) do
        if type(dev) == "table" then pcall(hl.device, dev) end
    end
    if ipad.parked == true then pcall(function() alchemos_ws10:set_enabled(false) end) end
end
