local home = os.getenv("HOME")

-- ~/.local/bin first, so `caelestia` is the nixGL wrapper. Checked because every reload runs this file again
local path = os.getenv("PATH")
local function has(dir) return (":" .. path .. ":"):find(":" .. dir .. ":", 1, true) end
local new = path
if not has(home .. "/.nix-profile/bin") then new = new .. ":" .. home .. "/.nix-profile/bin" end
if not has("/snap/bin") then new = new .. ":/snap/bin" end
if not has(home .. "/.local/bin") then new = home .. "/.local/bin:" .. new end
if new ~= path then hl.env("PATH", new) end

-- Which GPU draws the desktop: "nvidia" or "intel" in ~/.config/caelestia/gpu, used from the next login.
-- On this Dell the laptop panel and the HDMI port are both wired to Intel, so "intel" lets the NVIDIA card sleep.
-- Card numbers can change between boots and by-path names contain ":", so look the numbers up each time
local gpu_file = io.open(home .. "/.config/caelestia/gpu")
local gpu = gpu_file and gpu_file:read("l") or "intel"
if gpu_file then gpu_file:close() end
if gpu == "nvidia" then
    local function card(pci)
        local pipe = io.popen("readlink -f '/dev/dri/by-path/pci-" .. pci .. "-card'")
        local dev = pipe and pipe:read("l") or ""
        if pipe then pipe:close() end
        return dev:match("^/dev/dri/card%d+$")
    end
    local nvidia, intel = card("0000:01:00.0"), card("0000:00:02.0")
    if nvidia and intel then
        hl.env("AQ_DRM_DEVICES", nvidia .. ":" .. intel)
        hl.env("CAELESTIA_GPU", "nvidia") -- read by ~/.local/bin/caelestia
    end
end

-- Vietnamese input: fcitx5 with Unikey, same settings and switch key as in GNOME
hl.env("XMODIFIERS", "@im=fcitx")
hl.env("QT_IM_MODULE", "fcitx")
hl.env("SDL_IM_MODULE", "fcitx")

-- The Nix-built shell can't load the default Qt theme plugin, so name the icon theme directly
hl.env("QS_ICON_THEME", "Papirus-Dark")

-- Same layout as in GNOME: the HDMI screen, at its highest refresh rate, above the laptop panel
hl.monitor({ output = "HDMI-A-1", mode = "highrr", position = "0x0", scale = 1 })
hl.monitor({ output = "eDP-1", mode = "1920x1200@60", position = "0x1080", scale = 1 })

-- Main screen: gets the cursor at login. "eDP-1" is the laptop, "HDMI-A-1" the external screen
hl.config({ cursor = { default_monitor = "eDP-1" } })

-- Each screen has its own 10 workspaces: 1-10 on the first (the laptop), 11-20 on the second, and so on. The bar
-- shows one strip per 10 (caelestia/nix/monitor-strips.patch), and SUPER + 1..0 stays within the current 10.
-- Hyprland gives a screen the same id again when it is plugged back in.
-- rules_only: on a config reload (every wallpaper change reloads the colour scheme) don't move anything
local function split_workspaces(rules_only)
    local focused, moved = hl.get_active_monitor(), false
    for _, m in ipairs(hl.get_monitors()) do
        local first = m.id * 10 + 1
        for id = first, first + 9 do
            hl.workspace_rule({ workspace = tostring(id), monitor = m.name, default = id == first })
            local ws = hl.get_workspace(id)
            if not rules_only and ws and ws.monitor and ws.monitor.name ~= m.name then
                hl.dispatch(hl.dsp.workspace.move({ workspace = id, monitor = m.name }))
                moved = true
            end
        end
    end
    if rules_only then return end
    for _, m in ipairs(hl.get_monitors()) do
        local first, cur = m.id * 10 + 1, m.active_workspace
        if cur and (cur.id < first or cur.id > first + 9) then
            hl.dispatch(hl.dsp.focus({ monitor = m.name }))
            hl.dispatch(hl.dsp.focus({ workspace = first }))
            moved = true
        end
    end
    if moved and focused then hl.dispatch(hl.dsp.focus({ monitor = focused.name })) end
end
split_workspaces(true)
hl.on("hyprland.start", function() split_workspaces() end)
hl.on("monitor.layout_changed", function() split_workspaces() end)

-- Previous / next workspace of the screen in use, stopping at the ends of its 10
for step, keys in pairs({
    [-1] = { "SUPER + J", "CTRL + SUPER + Left", "SUPER + Page_Up", "SUPER + mouse_up" },
    [1] = { "SUPER + K", "CTRL + SUPER + Right", "SUPER + Page_Down", "SUPER + mouse_down" },
}) do
    for _, key in ipairs(keys) do
        hl.bind(key, function()
            local ws = hl.get_active_workspace()
            if not ws or ws.id < 1 then return end
            local id = ws.id + step
            if math.floor((id - 1) / 10) == math.floor((ws.id - 1) / 10) then
                hl.dispatch(hl.dsp.focus({ workspace = id }))
            end
        end, { repeating = not key:find("mouse") })
    end
end

-- The default stop/restart keys call `qs`, which the Nix install does not put on PATH
for _, key in ipairs({ "CTRL + SUPER + SHIFT + R", "CTRL + SUPER + ALT + R" }) do hl.unbind(key) end
hl.bind("CTRL + SUPER + SHIFT + R", hl.dsp.exec_cmd(home .. "/.local/bin/shell-restart kill"), { release = true })
hl.bind("CTRL + SUPER + ALT + R", hl.dsp.exec_cmd(home .. "/.local/bin/shell-restart"), { release = true })

-- Touchpad pointer speed (-1 to 1), same as it was in GNOME. Name from `hyprctl devices`
hl.device({ name = "ven_27c6:00-27c6:0f60-touchpad", sensitivity = 0.41 })

-- Mouse pointer speed, same as it was in GNOME; the touchpad line above overrides it
hl.config({ input = { sensitivity = -0.64 } })

-- Drag a window's edge, or the gap between two windows, to resize
hl.config({ general = { resize_on_border = true, extend_border_grab_area = 15 } })

-- Screenshot: drag for a region, click for the whole screen, then click the notification to draw on it
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd(home .. "/.local/bin/capture shot"))

-- Clipboard history with image previews: Enter pastes, Shift + Delete removes, Escape closes
hl.bind("SUPER + V", hl.dsp.global("caelestia:clipboard"))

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

-- Solid OnlyOffice: at the default 95 % opacity the wallpaper stains the white pages
hl.window_rule({ match = { class = "ONLYOFFICE" }, opacity = "1 override" })

-- Emergency exit to the login screen, works even if Caelestia is broken
hl.bind("CTRL + SUPER + SHIFT + Escape", hl.dsp.exit())

hl.on("hyprland.start", function()
    hl.exec_cmd("systemctl --user start hyprpolkitagent") -- password prompts; polkit-gnome is not on Ubuntu 24.04
    hl.exec_cmd("fcitx5 -d --replace")
end)
