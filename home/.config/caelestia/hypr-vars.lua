return {
    browser     = "brave-browser",
    editor      = "gnome-text-editor",
    fileExplorer = os.getenv("HOME") .. "/.local/bin/arke",
    terminal    = "/snap/bin/ghostty", -- snap; full path because the session PATH may lack /snap/bin
    -- Caelestia also writes the cursor to GNOME's settings, so keep the one used in GNOME
    -- (theme in ~/.local/share/icons/macOS, linked from ~/.icons)
    cursorTheme = "macOS",
    cursorSize  = 32,
    -- SUPER + SHIFT + S is bound to ~/.local/bin/capture in hypr-user.lua
    kbScreenshotFreeze = {},
    -- SUPER + W is the next-wallpaper key in hypr-user.lua
    kbBrowser = {},

    -- Mac-style: 3-finger swipe for workspaces, sleep gesture moved to 5 fingers so it can't fire by accident
    workspaceSwipeFingers = 3,
    gestureFingersMore    = 5,
    -- Special workspace show/hide (swipe up/down) moved from 3 to 4 fingers so it doesn't fire by accident
    gestureFingers        = 4,

    -- SUPER + F maximizes (bar visible), SUPER + ALT + F is true fullscreen
    kbWindowFullscreen         = "SUPER + ALT + F",
    kbWindowBorderedFullscreen = "SUPER + F",

    -- SUPER + P is the display mode menu (hypr-user.lua), so pinning a window moves to SUPER + SHIFT + P
    kbPinWindow = "SUPER + SHIFT + P",

    -- SUPER + J / SUPER + K: previous / next workspace
    kbNextWs = { "SUPER + mouse_down", "CTRL + SUPER + Right", "SUPER + Page_Down", "SUPER + K" },
    kbPrevWs = { "SUPER + mouse_up", "CTRL + SUPER + Left", "SUPER + Page_Up", "SUPER + J" },
    kbShowPanels = {},

    -- ALT + Tab opens the window switcher: in hypr-user.lua
    kbWindowCycleNext = {},
    kbWindowCyclePrev = {},

    -- SUPER + ALT + Left / Right move the window to the previous / next workspace instead of resizing it
    kbMoveWinToWsNext     = { "SUPER + ALT + mouse_down", "SUPER + ALT + Page_Down", "CTRL + SUPER + SHIFT + Right", "SUPER + ALT + Right" },
    kbMoveWinToWsPrev     = { "SUPER + ALT + mouse_up", "SUPER + ALT + Page_Up", "CTRL + SUPER + SHIFT + Left", "SUPER + ALT + Left" },
    kbWindowDecreaseWidth = "SUPER + Minus",
    kbWindowIncreaseWidth = "SUPER + Equal",

    -- SUPER + M exits Hyprland, SUPER + Space switches input method, SUPER + V opens the clipboard popup: all in hypr-user.lua
    kbMusicWs      = {},
    kbClipboard    = {},
    kbClipboardDel = {},
}
