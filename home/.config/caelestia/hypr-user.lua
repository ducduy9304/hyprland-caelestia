local home = os.getenv("HOME")

-- Put the nixGL wrapper in ~/.local/bin ahead of the plain Nix binary.
-- Checked first because every `hyprctl reload` runs this file again.
-- ~/.nix-profile/bin goes last for apps the 24.04 archive lacks (swappy); GDM sessions never add it.
local path = os.getenv("PATH")
local function has(dir) return (":" .. path .. ":"):find(":" .. dir .. ":", 1, true) end
local new = path
if not has(home .. "/.nix-profile/bin") then new = new .. ":" .. home .. "/.nix-profile/bin" end
if not has(home .. "/.local/bin") then new = home .. "/.local/bin:" .. new end
if new ~= path then hl.env("PATH", new) end

-- Vietnamese input with fcitx5-bamboo; GTK_IM_MODULE stays unset so GTK uses Wayland text-input.
-- The same values live in ~/.config/environment.d/90-fcitx5.conf for the GNOME session.
hl.env("XMODIFIERS", "@im=fcitx")
hl.env("QT_IM_MODULE", "fcitx")
hl.env("SDL_IM_MODULE", "fcitx")

-- The Nix-built shell can't load the qtengine Qt plugin, so give Quickshell the icon theme directly
hl.env("QS_ICON_THEME", "Papirus-Dark")

-- BIOS dGPU (G-Sync) mode: every connected screen is on NVIDIA, so point apps at its VA-API and GLX.
-- Hybrid mode keeps the AMD defaults. ~/.local/bin/caelestia does a similar check for nixGL.
local probe = io.popen([[for s in /sys/class/drm/card*-*/status; do
    [ "$(cat "$s")" = connected ] || continue
    n=$(basename "$(dirname "$s")"); cat "/sys/class/drm/${n%%-*}/device/vendor"
done]])
local vendors = probe and probe:read("*a") or ""
if probe then probe:close() end
-- Only when every connected screen is on NVIDIA: an Intel or AMD screen means the iGPU renders.
if vendors:find("0x10de", 1, true) and not vendors:gsub("0x10de", ""):find("0x") then
    hl.env("LIBVA_DRIVER_NAME", "nvidia")
    hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
end

-- GNOME/Mac-style capture: drag for a region, click for the whole screen
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd(home .. "/.local/bin/capture shot"))
-- SUPER + SHIFT + R again stops recording
hl.bind("SUPER + SHIFT + R", hl.dsp.exec_cmd(home .. "/.local/bin/capture record"))

-- Mac-style touchpad: two-finger click is right click
hl.config({ input = { touchpad = { clickfinger_behavior = true } } })

-- Num Lock on after login
hl.config({ input = { numlock_by_default = true } })

-- Speed for every mouse, wired or wireless, whatever its device name
hl.config({ input = {
    sensitivity   = 0.0,    -- pointer speed: -1 (slowest) to 1 (fastest)
    accel_profile = "flat", -- no acceleration
} })

-- Drag the gap between windows to resize them, like GNOME
hl.config({ general = { resize_on_border = true, extend_border_grab_area = 15 } })

-- New windows always split to the right/bottom instead of following the mouse
hl.config({ dwindle = { force_split = 2 } })

-- Workspaces follow the monitor layout: 1, 2, 3... from left to right, so the leftmost screen always has workspace 1.
-- The main screen (picked in the SUPER + P popup, saved here as its description; without it, the leftmost) only
-- decides where the cursor starts at login
local main_file = home .. "/.local/state/display-main"
-- rules_only: on a config reload (every wallpaper change reloads the colour scheme) set the rules but leave focus alone
local function order_workspaces(rules_only)
    local f = io.open(main_file)
    local main = f and f:read("l")
    if f then f:close() end
    local mons = hl.get_monitors()
    table.sort(mons, function(a, b)
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    local cursor_mon = mons[1]
    for _, m in ipairs(mons) do
        if m.description == main then cursor_mon = m end
    end
    if cursor_mon then hl.config({ cursor = { default_monitor = cursor_mon.name } }) end
    local focused = hl.get_active_monitor()
    local moved = false
    for i, m in ipairs(mons) do
        hl.workspace_rule({ workspace = tostring(i), monitor = m.name, default = true })
        local ws = hl.get_workspace(i)
        if not rules_only and ws and ws.monitor and ws.monitor.name ~= m.name then
            hl.dispatch(hl.dsp.workspace.move({ workspace = i, monitor = m.name }))
            hl.dispatch(hl.dsp.focus({ workspace = i })) -- a moved workspace is not shown on its new screen by itself
            moved = true
        end
    end
    -- A screen left on an empty workspace with another number (its own was emptied and removed) gets its own back
    for i, m in ipairs(mons) do
        local cur = m.active_workspace
        if not rules_only and cur and cur.id ~= i and cur.windows == 0 then
            hl.dispatch(hl.dsp.focus({ monitor = m.name }))
            hl.dispatch(hl.dsp.focus({ workspace = i }))
            moved = true
        end
    end
    if moved and focused then hl.dispatch(hl.dsp.focus({ monitor = focused.name })) end
end
-- Global so bin/display-mode can apply a new main screen: hyprctl eval 'order_workspaces()'
_G.order_workspaces = order_workspaces
order_workspaces(true)
hl.on("hyprland.start", function() order_workspaces() end)
hl.on("monitor.layout_changed", function() order_workspaces() end)

-- Fullscreen HDR video made Hyprland switch the monitor to HDR, which is slow and fails without a 10-bit link
hl.config({ render = { cm_auto_hdr = 0 } })

-- Next wallpaper in ~/Pictures/Wallpapers, in order (SUPER + W no longer opens the browser, see hypr-vars.lua)
hl.bind("SUPER + W", hl.dsp.exec_cmd(home .. "/.local/bin/wallpaper-next"))

-- English / Vietnamese with an EN/VI notification (fcitx5 never sees SUPER + Space, Hyprland takes it first)
hl.bind("SUPER + Space", hl.dsp.exec_cmd(home .. "/.local/bin/fcitx5-switch"))

-- Clipboard history popup with image previews on SUPER + V (caelestia/nix/clipboard.patch, bin/clipboard).
-- Inside it: Enter pastes, Shift + Delete removes an entry, Escape closes.
hl.bind("SUPER + V", hl.dsp.global("caelestia:clipboard"))

-- SUPER + P: Extend / Duplicate / PC screen only / Second screen only, like Win + P (bin/display-mode)
hl.bind("SUPER + P", hl.dsp.exec_cmd(home .. "/.local/bin/display-mode"))
hl.window_rule({ match = { class = "dev.local.DisplayPicker" }, float = true, center = true, pin = true, stay_focused = true, border_size = 0, rounding = 28 })

-- SUPER + M quits to the login screen (Caelestia's music workspace key is turned off in hypr-vars.lua)
hl.bind("SUPER + M", hl.dsp.exit())

-- SUPER + SHIFT + arrow moves the window; with no window on that side it re-splits the pair
-- so the window lands on that side (left/right pair + down = top/bottom, window at the bottom)
local function window_pos(axis)
    return hl.get_active_window().at[axis]
end

local function move_or_split(dir)
    local w = hl.get_active_window()
    if not w or w.floating or not w.workspace then return end
    local axis = (dir == "up" or dir == "down") and "y" or "x"
    local want_bigger = dir == "down" or dir == "right"
    -- Far edge of a window on the side we move to (bottom for down, left for left, ...)
    local function edge(win)
        if want_bigger then return win.at[axis] + win.size[axis] end
        return win.at[axis]
    end
    local function beyond(win)
        if want_bigger then return win.at[axis] >= edge(w) - 2 end
        return win.at[axis] + win.size[axis] <= w.at[axis] + 2
    end

    local has_beyond, shares_edge = false, false
    for _, o in ipairs(hl.get_windows()) do
        if o.address ~= w.address and not o.floating and not o.hidden and o.mapped
            and o.workspace and o.workspace.id == w.workspace.id then
            if beyond(o) then has_beyond = true end
            if math.abs(edge(o) - edge(w)) <= 2 then shares_edge = true end
        end
    end

    if has_beyond then
        hl.dispatch(hl.dsp.window.move({ direction = dir }))
        return
    end
    -- Already alone on that edge (or alone on the workspace): Hyprland's move would scramble the layout
    if not shares_edge then return end

    -- Side by side: try toggle split, then toggle + swap, keep whichever puts the window furthest that way
    local function better(a, b) if want_bigger then return a > b else return a < b end end
    local p0 = window_pos(axis)
    hl.dispatch(hl.dsp.layout("togglesplit"))
    local p1 = window_pos(axis)
    hl.dispatch(hl.dsp.layout("swapsplit"))
    local p2 = window_pos(axis)
    if better(p2, p1) and better(p2, p0) then return end
    hl.dispatch(hl.dsp.layout("swapsplit"))
    if better(p1, p0) then return end
    hl.dispatch(hl.dsp.layout("togglesplit"))
end

for _, dir in ipairs({ "left", "right", "up", "down" }) do
    hl.unbind("SUPER + SHIFT + " .. dir)
    hl.bind("SUPER + SHIFT + " .. dir, function() move_or_split(dir) end)
end

-- ALT + Tab opens the shell's window switcher (caelestia/nix/switcher.patch): previews of all windows,
-- most recently used first. Tab moves the selection, releasing ALT focuses it, ALT + Escape cancels.
local switcher_open = false

local function switcher_send(action)
    hl.dispatch(hl.dsp.global("caelestia:switcher" .. action))
end

hl.bind("ALT + Tab", function()
    switcher_open = true
    switcher_send("Next")
end, { repeating = true })
hl.bind("SHIFT + ALT + Tab", function()
    switcher_open = true
    switcher_send("Prev")
end, { repeating = true })
hl.bind("ALT + Escape", function()
    switcher_open = false
    switcher_send("Cancel")
end)

-- A release bind on ALT only fires after a lone tap of ALT, never after ALT + Tab, so watch the raw key events.
local KEY_LEFTALT = 64   -- xkb key codes (evdev code + 8), as the event reports them
local KEY_RIGHTALT = 108
hl.on("input.keyboard.key", function(key, _time, pressed)
    if switcher_open and pressed == 0 and (key == KEY_LEFTALT or key == KEY_RIGHTALT) then
        switcher_open = false
        switcher_send("Commit")
    end
end)

-- Caelestia's kill/restart keys call `qs`, which the Nix install does not put on PATH, and chain commands with ";",
-- which exec_cmd does not run through a shell. bin/shell-restart also stops shells left over from an older build
for _, key in ipairs({ "CTRL + SUPER + SHIFT + R", "CTRL + SUPER + ALT + R" }) do hl.unbind(key) end
hl.bind("CTRL + SUPER + SHIFT + R", hl.dsp.exec_cmd(home .. "/.local/bin/shell-restart kill"), { release = true })
hl.bind("CTRL + SUPER + ALT + R", hl.dsp.exec_cmd(home .. "/.local/bin/shell-restart"), { release = true })

-- The shell can crash on resume, when the screens drop out for a moment (NVIDIA re-reads their EDID), and
-- nothing starts it again: no bar, launcher or panels. A few seconds after a screen comes back, start it if gone
hl.on("monitor.added", function()
    hl.timer(function() hl.exec_cmd(home .. "/.local/bin/shell-restart ensure") end, { timeout = 3000, type = "oneshot" })
end)

-- Emergency exit back to the login screen, works even if Caelestia is broken
hl.bind("CTRL + SUPER + SHIFT + Escape", hl.dsp.exit())

-- SUPER + J / SUPER + K switch workspaces (see hypr-vars.lua)

-- Mac-style keys (SUPER = Cmd)
hl.bind("SUPER + Tab", hl.dsp.window.cycle_next())
hl.bind("SUPER + CTRL + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
hl.bind("SUPER + CTRL + Q", hl.dsp.global("caelestia:lock"))

-- 4-finger pinch in opens the launcher, like Launchpad
hl.gesture({
    fingers   = 4,
    direction = "pinchin",
    action    = function() hl.dispatch(hl.dsp.global("caelestia:launcher")) end,
})

hl.on("hyprland.start", function()
    -- polkit-gnome is not packaged on Ubuntu 26.04
    hl.exec_cmd("systemctl --user start hyprpolkitagent")
    hl.exec_cmd("fcitx5 -d --replace")
    -- Hyprland doesn't run ~/.config/autostart, so start the NetBird tray here
    hl.exec_cmd("netbird-ui")
    -- GNOME turns Bluetooth off with an rfkill block that systemd-rfkill restores at boot.
    -- The shell's toggle only sets Powered, which BlueZ refuses while blocked, so it flips straight back off
    hl.exec_cmd("rfkill unblock bluetooth")
    -- Without a pairing agent BlueZ rejects pairings that need a confirmation (most keyboards)
    hl.exec_cmd(home .. "/.local/bin/bt-agent")
    -- localsearch-3.service only starts with XDG_SESSION_CLASS=user in the user manager (GNOME imports it).
    -- Without it the Tracker D-Bus activation hangs for 120 s and Nautilus waits on it
    hl.exec_cmd("systemctl --user import-environment XDG_SESSION_CLASS")
end)

-- Every screen runs at its highest refresh rate unless monitors.lua or the saved layout names it.
-- The dots' default rule asks for "preferred", which is often 60 Hz even on a 120/144 Hz screen.
-- HDMI-A-1 also overrides a fixed 1920x1080@99.65 rule that once held a 144 Hz screen at 100 Hz
hl.monitor({ output = "", mode = "highrr", position = "auto", scale = 1 })
hl.monitor({ output = "HDMI-A-1", mode = "highrr", position = "auto", scale = 1 })

-- Hand-written monitor rules (~/.config/hypr/monitors.lua, hl.monitor lines), if any
pcall(require, "monitors")

-- The live layout (what wdisplays sets) is saved whenever every screen is on and none is mirrored, keyed by
-- description since connector names change, and put back at login. Screens not plugged in keep their entry.
-- Super + P modes switch screens off or mirror them, so they are never saved (bin/display-mode)
local layout_file = home .. "/.local/state/display-layout.lua"
local ok_layout, saved_layout = pcall(dofile, layout_file)
if not ok_layout or type(saved_layout) ~= "table" then saved_layout = {} end

for desc, s in pairs(saved_layout) do
    hl.monitor({ output = "desc:" .. desc, mode = s.mode, position = s.position, scale = s.scale, transform = s.transform })
end

-- Super + P puts a screen back where it was saved (or its preferred mode) by connector name
function _G.restore_screen(name, desc)
    local s = saved_layout[desc] or { mode = "preferred", position = "auto", scale = 1, transform = 0 }
    hl.monitor({ output = name, mode = s.mode, position = s.position, scale = s.scale, transform = s.transform,
        disabled = false, mirror = "" })
end

local function save_layout()
    local mons = {}
    for _, m in ipairs(hl.get_monitors({ all = true })) do
        if m.name ~= "FALLBACK" then
            if not m.enabled or m.is_mirror then return end
            mons[#mons + 1] = m
        end
    end
    -- Never save screens that overlap: Super + P "Extend" would put them back on top of each other
    local function box(m)
        local w, h = m.width / m.scale, m.height / m.scale
        if m.transform % 2 == 1 then w, h = h, w end -- 90/270 degree rotations swap width and height
        return m.x, m.y, m.x + w, m.y + h
    end
    for i = 1, #mons do
        local ax1, ay1, ax2, ay2 = box(mons[i])
        for j = i + 1, #mons do
            local bx1, by1, bx2, by2 = box(mons[j])
            if ax1 < bx2 and bx1 < ax2 and ay1 < by2 and by1 < ay2 then return end
        end
    end
    local changed = false
    for _, m in ipairs(mons) do
        local s = { mode = string.format("%dx%d@%.3f", m.width, m.height, m.refresh_rate),
            position = string.format("%dx%d", m.x, m.y), scale = m.scale, transform = m.transform }
        local old = saved_layout[m.description]
        if not old or old.mode ~= s.mode or old.position ~= s.position or old.scale ~= s.scale or old.transform ~= s.transform then
            saved_layout[m.description], changed = s, true
        end
    end
    if not changed then return end
    local lines = { "-- Written by hypr-user.lua whenever the monitor layout changes" , "return {" }
    for desc, s in pairs(saved_layout) do
        lines[#lines + 1] = string.format("    [%q] = { mode = %q, position = %q, scale = %s, transform = %d },",
            desc, s.mode, s.position, s.scale, s.transform)
    end
    lines[#lines + 1] = "}"
    os.execute("mkdir -p '" .. home .. "/.local/state'")
    local f = io.open(layout_file, "w")
    if f then
        f:write(table.concat(lines, "\n"), "\n")
        f:close()
    end
end

hl.on("monitor.layout_changed", save_layout)
