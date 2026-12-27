-- Only my own choices; everything else stays at Caelestia's defaults (~/.config/hypr/variables.lua)
return {
    terminal      = "/snap/bin/ghostty",
    fileExplorer  = os.getenv("HOME") .. "/.local/bin/arke",
    cursorTheme   = "macOS",
    cursorSize    = 32,

    -- The default apps (Firefox as browser, VSCodium, pwvucontrol) are not what this machine uses or has
    browser       = "brave-browser",
    editor        = "gnome-text-editor",
    audioSettings = "pavucontrol",

    -- The default suspend-then-hibernate does nothing here: 4 GB swap is too small to hibernate
    sleepGestureCmd = "systemctl suspend",

    -- Touchpad: 3 fingers sideways switch workspaces; special workspace moves to 4 and sleep to 5 fingers
    workspaceSwipeFingers = 3,
    gestureFingers        = 4,
    gestureFingersMore    = 5,

    -- SUPER + F maximizes (bar stays visible), SUPER + ALT + F is true fullscreen
    kbWindowBorderedFullscreen = "SUPER + F",
    kbWindowFullscreen         = "SUPER + ALT + F",

    -- SUPER + J / K: previous / next workspace (K no longer opens all panels)
    kbPrevWs     = { "SUPER + mouse_up", "CTRL + SUPER + Left", "SUPER + Page_Up", "SUPER + J" },
    kbNextWs     = { "SUPER + mouse_down", "CTRL + SUPER + Right", "SUPER + Page_Down", "SUPER + K" },
    kbShowPanels = {},

    -- Bound in hypr-user.lua instead: screenshot, window switcher, clipboard popup
    kbScreenshotFreeze = {},
    kbWindowCycleNext  = {},
    kbWindowCyclePrev  = {},
    kbClipboard        = {},
}
