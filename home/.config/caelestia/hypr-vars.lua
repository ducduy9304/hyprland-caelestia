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

    -- SUPER + K no longer opens all panels: it goes to the next workspace, see hypr-user.lua
    kbShowPanels = {},

    -- Bound in hypr-user.lua instead: previous / next workspace, screenshot, window switcher, clipboard popup
    kbPrevWs           = {},
    kbNextWs           = {},
    kbScreenshotFreeze = {},
    kbWindowCycleNext  = {},
    kbWindowCyclePrev  = {},
    kbClipboard        = {},
}
