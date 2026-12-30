#!/usr/bin/env bash
# Set up Hyprland + Caelestia with this repo's configs next to GNOME, on Ubuntu 24.04 or 26.04.
#
#   ./install.sh             run every step, asking before each one
#   ./install.sh --leds      also set up the PC case LEDs (only for the hardware listed in AGENTS.md)
#   ./install.sh --dry-run   only print what would be done
#   ./install.sh STEP...     run single steps: safety hyprland apps nix config dots leds check
#
# Safe to run again: finished work is skipped. Configs are linked, not copied, so keep this clone where
# it is. Files that are in the way move to ~/config-backup-<date>/replaced. GNOME is never removed.
# AGENTS.md explains every step and covers other distros.
set -euo pipefail

repo=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
backup="$HOME/config-backup-$(date +%F)"
dots_commit=7845d28
peazip_version=11.4.0
peazip_sha256=d63dfeeeca7f5d78144c9d6f0921ed11c584b8c6b6e6d2e48c33ae767656dff6
default_steps=(safety hyprland apps nix config dots check)
led_files='^\.(config/systemd/user/(led-sync|cooler-display)\.service|local/bin/leds|local/share/pc-leds/.*)$'
dry=0
PATH="$HOME/.local/bin:$HOME/.nix-profile/bin:$PATH:/nix/var/nix/profiles/default/bin"

say() { printf '\n\033[1;34m== %s\033[0m\n' "$*"; }
note() { printf '   %s\n' "$*"; }
warn() { printf '\033[1;33m!! %s\033[0m\n' "$*" >&2; }
die() { printf '\033[1;31mxx %s\033[0m\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null; }
installed() { [[ $(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null) == installed ]]; }

# Run a command, or only print it with --dry-run
run() {
    printf '\033[2m+ %s\033[0m\n' "$*"
    (( dry )) || "$@"
}

confirm() {
    local answer
    (( dry )) && return 0
    read -rp "$1 [Y/n] " answer
    [[ ${answer,,} != n* ]]
}

# apt asks before it removes anything; on top of that, refuse to touch GNOME, the drivers or the kernel
apt_install() {
    local package missing=() plan removed
    for package; do installed "$package" || missing+=("$package"); done
    (( ${#missing[@]} )) || { note "Packages already installed"; return; }
    if (( ! dry )); then
        plan=$(apt-get -s install "${missing[@]}") || die "apt cannot install: ${missing[*]}"
        removed=$(awk '/^Remv/ {print $2}' <<< "$plan")
        if grep -E '^(gdm3|gnome-shell|ubuntu-desktop|nvidia-|libnvidia-|mesa-|libgl|linux-)' <<< "$removed"; then
            die "apt wants to remove the packages above. Stopped before changing anything"
        fi
        [[ -z $removed ]] || warn "apt will REMOVE: ${removed//$'\n'/ }"
    fi
    run sudo apt install "${missing[@]}"
}

# Install a file under system/etc into /etc, unless it is already there
install_etc() {
    sudo_cmp "$repo/system/etc/$1" "/etc/$1" || run sudo install -Dm 644 "$repo/system/etc/$1" "/etc/$1"
}
sudo_cmp() { (( ! dry )) && sudo cmp -s "$1" "$2"; }

# Link files of home/ (paths on stdin) into ~
link_files() {
    local file source target
    while read -r file; do
        source="$repo/home/$file" target="$HOME/$file"
        [[ $(readlink -f "$target") == "$source" ]] && continue
        if [[ -e $target || -L $target ]] && ! cmp -s "$source" "$target"; then
            run mkdir -p "$(dirname "$backup/replaced/$file")"
            run mv --backup=numbered "$target" "$backup/replaced/$file"
        fi
        run mkdir -p "$(dirname "$target")"
        run ln -sfn "$source" "$target"
    done
}

# nix_add PROGRAM INSTALLABLE: install it unless the Nix profile already has the program
nix_add() {
    if [[ -x $HOME/.nix-profile/bin/$1 ]]; then note "$1 already installed"; else run nix profile add "$2"; fi
}

preflight() {
    (( EUID )) || die "Run this as your normal user; it calls sudo where needed"
    . /etc/os-release
    [[ $ID == ubuntu && $VERSION_ID =~ ^(24|26)\.04$ ]] ||
        die "Only Ubuntu 24.04 and 26.04 are supported, this is $PRETTY_NAME. See AGENTS.md for other distros"
    [[ $(uname -m) == x86_64 ]] || die "The Nix flake only builds for x86_64"
    release=$VERSION_ID

    local branch free driver
    branch=$(git -C "$repo" branch --show-current 2>/dev/null || true)
    if [[ $branch == ubuntu-* && $branch != "ubuntu-$release" ]]; then
        warn "This is the $branch branch on Ubuntu $release. Its terminal and workarounds are made for the other release"
        confirm "Continue anyway?" || exit 1
    fi
    free=$(df --output=avail -BG / | tail -1 | tr -dc 0-9)
    (( free >= 15 )) || warn "Only $free GB free on /; the snapshot and Nix need about 15 GB"
    driver=$(cat /sys/module/nvidia/version 2>/dev/null || true)
    if [[ -n $driver && ${driver%%.*} -lt 555 ]]; then
        warn "NVIDIA driver $driver is too old for Hyprland; install 555 or newer first"
        confirm "Continue anyway?" || exit 1
    fi
}

step_safety() {
    if compgen -G "$HOME/config-backup-*/.complete" >/dev/null; then
        note "The config backup is already there"
    else
        run rsync -a "$HOME/.config/" "$backup/"
        run touch "$backup/.complete"
    fi
    apt_install timeshift
    if (( ! dry )) && sudo timeshift --list | grep -q "before hyprland"; then
        note "Snapshot already there"
    else
        note "The first snapshot can take 20 minutes"
        run sudo timeshift --create --rsync --comments "before hyprland"
    fi
    # With autologin GDM never shows the session menu, so GNOME could not be picked if Hyprland breaks
    if grep -qs '^AutomaticLoginEnable *= *[Tt]rue' /etc/gdm3/custom.conf; then
        run sudo sed -i 's/^AutomaticLoginEnable *=.*/AutomaticLoginEnable=false/' /etc/gdm3/custom.conf
    fi
}

step_hyprland() {
    local version
    if ! grep -qrs cppiber/hyprland /etc/apt/sources.list.d; then
        apt_install ppa-purge
        run sudo add-apt-repository -y ppa:cppiber/hyprland
        run sudo apt update || warn "apt update reported errors; an unrelated old repo is harmless"
    fi
    version=$(apt-cache policy hyprland | awk '/Candidate:/ {print $2}')
    if (( ! dry )) && ! dpkg --compare-versions "${version:-0}" ge 0.55; then
        die "Hyprland ${version:-(none)} is too old for the Lua config (0.55 or newer). Check the PPA"
    fi
    apt_install hyprland xdg-desktop-portal-hyprland hyprlock hypridle hyprpicker hyprpolkitagent kitty
}

step_apps() {
    local packages=(foot thunar fuzzel cliphist gammastep trash-cli fonts-jetbrains-mono brightnessctl grim slurp
        wl-clipboard libnotify-bin python3-gi gir1.2-gtk-4.0 jq btop git curl nautilus xdg-desktop-portal-gtk
        gnome-keyring papirus-icon-theme wdisplays
        fcitx5 fcitx5-bamboo fcitx5-frontend-gtk3 fcitx5-frontend-gtk4 fcitx5-frontend-qt6 fcitx5-config-qt)
    local work
    if [[ $release == 24.04 ]]; then packages+=(gnome-terminal); else packages+=(swappy ptyxis); fi
    # The terminal the configs start, whichever release this branch was made for
    grep -q '^ *terminal *= "gnome-terminal' "$repo/home/.config/caelestia/hypr-vars.lua" && packages+=(gnome-terminal)
    apt_install "${packages[@]}"

    if ! installed peazip && confirm "Install PeaZip $peazip_version (archiver, from its GitHub releases)?"; then
        work=$(mktemp -d)
        run curl -fL -o "$work/peazip.deb" "https://github.com/peazip/PeaZip/releases/download/$peazip_version/peazip_$peazip_version.LINUX.Qt6-1_amd64.deb"
        (( dry )) || sha256sum -c <<< "$peazip_sha256  $work/peazip.deb" || die "The PeaZip download is damaged"
        chmod 755 "$work" # apt reads the file as its own user
        local extra=(python3-nautilus)
        [[ $release == 24.04 ]] && extra+=(libqt6printsupport6t64) # missing from the .deb's dependencies
        run sudo apt install "$work/peazip.deb" "${extra[@]}"
        rm -rf "$work"
    fi
}

step_nix() {
    local installer
    if ! have nix; then
        installer=$(mktemp)
        run curl -fsSL -o "$installer" https://install.determinate.systems/nix
        run sh "$installer" install
        rm -f "$installer"
    fi
    note "The first build of the shell takes about 10 minutes"
    nix_add caelestia "path:$repo/home/.config/caelestia/nix"
    nix_add nixGLIntel github:nix-community/nixGL#nixGLIntel
    if [[ $release == 24.04 ]]; then
        nix_add swappy nixpkgs#swappy
        nix_add nvtop nixpkgs#nvtop
    fi
    if [[ -r /sys/module/nvidia/version ]]; then
        if [[ -x $HOME/.nix-profile/bin/nixGLNvidia-$(< /sys/module/nvidia/version) ]]; then
            note "nixGLNvidia matches the driver"
        else
            run "$repo/home/.local/bin/install-nixgl-nvidia"
        fi
    fi
    # Without this path the lock screen rejects the right password
    install_etc tmpfiles.d/nix-unix-chkpwd.conf
    run sudo systemd-tmpfiles --create /etc/tmpfiles.d/nix-unix-chkpwd.conf
    # Screen recording without a password prompt
    install_etc polkit-1/rules.d/50-gsr-kms-server.rules
}

step_config() {
    # Leave out what belongs to apps this PC does not have, and the LEDs (their own step)
    local skip="$led_files"
    have claude-desktop || skip+='|/com\.anthropic\.Claude\.desktop$'
    have coolercontrol || skip+='|/org\.coolercontrol\.CoolerControl\.desktop$'
    installed peazip || skip+='|peazip'
    git -C "$repo/home" ls-files | grep -vE "$skip" | link_files

    run mkdir -p "$HOME/Pictures/Wallpapers" "$HOME/Pictures/Screenshots" "$HOME/.local/state"
    if ! compgen -G "$HOME/Pictures/Wallpapers/*" >/dev/null; then
        run find /usr/share/backgrounds -maxdepth 1 -type f \( -name '*.jpg' -o -name '*.png' \) \
            -exec cp -t "$HOME/Pictures/Wallpapers" {} +
    fi
    run systemctl --user daemon-reload
    run systemctl --user enable cliphist-wipe.service
    # Ubuntu starts these in every session, where they fail on GeoClue; Caelestia runs its own gammastep
    run systemctl --user mask gammastep.service gammastep-indicator.service
}

step_dots() {
    local hypr="$HOME/.config/hypr" work wallpaper
    if [[ -f $hypr/hyprland.lua && -d $hypr/hyprland ]]; then
        note "Caelestia's Hyprland config is already there"
    else
        work=$(mktemp -d)
        run git clone -q https://github.com/caelestia-dots/caelestia.git "$work"
        run git -C "$work" checkout -q "$dots_commit"
        [[ ! -e $hypr ]] || run mv "$hypr" "$hypr.bak-$(date +%F-%H%M%S)"
        run cp -r "$work/hypr" "$hypr"
        rm -rf "$work"
    fi
    # Colours from the wallpaper. The CLI needs no GPU, so it runs without the nixGL wrapper
    if [[ ! -s $HOME/.local/state/caelestia/wallpaper/path.txt ]]; then
        wallpaper=$(find "$HOME/Pictures/Wallpapers" -maxdepth 1 -type f 2>/dev/null | sort | sed -n 1p)
        [[ -z $wallpaper ]] || run "$HOME/.nix-profile/bin/caelestia" wallpaper -f "$wallpaper" || warn "Wallpaper not set"
        run "$HOME/.nix-profile/bin/caelestia" scheme set -n dynamic -m dark -v tonalspot || warn "Colour scheme not set"
        # Outside Hyprland the CLI writes the colours in the old config format; the Lua config needs this one
        if [[ -f $hypr/scheme/current.conf && ! -e $hypr/scheme/current.lua ]]; then
            { echo "return {"; sed -nE 's/^\$(\w+) = (\w+)$/    \1 = "\2",/p' "$hypr/scheme/current.conf"; echo "}"; } > "$hypr/scheme/current.lua"
        fi
    fi
}

step_leds() {
    note "Only for the exact chips listed in AGENTS.md, \"Optional: PC case LEDs\""
    apt_install python3-pil
    git -C "$repo/home" ls-files | grep -E "$led_files" | link_files
    install_etc udev/rules.d/60-pc-leds.rules
    run sudo udevadm control --reload
    run sudo udevadm trigger
    run systemctl --user daemon-reload
    run systemctl --user enable led-sync.service cooler-display.service
    if [[ -s $HOME/.local/state/leds-mode ]]; then
        run "$HOME/.local/bin/leds" on
    else
        run "$HOME/.local/bin/leds" wallpaper
    fi
}

step_check() {
    local ok=1 app
    # check DESCRIPTION COMMAND...
    check() {
        local what=$1; shift
        if "$@" >/dev/null 2>&1; then
            printf '   \033[32mok\033[0m       %s\n' "$what"
        else
            printf '   \033[31mmissing\033[0m  %s\n' "$what"; ok=0
        fi
    }
    check "GNOME session is still installed" installed gnome-shell
    check "GDM is still installed" installed gdm3
    check "Hyprland session for the login screen" compgen -G "/usr/share/wayland-sessions/hyprland*.desktop"
    check "Caelestia's Hyprland config" test -f "$HOME/.config/hypr/hyprland.lua"
    check "This repo's configs" test -e "$HOME/.config/caelestia/hypr-user.lua"
    check "Caelestia shell and CLI" test -x "$HOME/.nix-profile/bin/caelestia"
    check "nixGL for Mesa" test -x "$HOME/.nix-profile/bin/nixGLIntel"
    [[ ! -r /sys/module/nvidia/version ]] ||
        check "nixGL for the NVIDIA driver" test -x "$HOME/.nix-profile/bin/nixGLNvidia-$(< /sys/module/nvidia/version)"
    check "Lock screen password helper" test -e /run/wrappers/bin/unix_chkpwd
    check "Vietnamese input (fcitx5)" have fcitx5
    for app in brave-browser code netbird-ui; do
        have "$app" || note "Not installed: $app. Get it from its vendor, or change it in hypr-vars.lua / hypr-user.lua"
    done
    (( ok )) || { warn "Something is missing; run its step again"; return 1; }
    cat <<EOF

   Next: log out, click your name, click the gear, choose Hyprland (not the uwsm one), log in.
   If it breaks: Ctrl + Alt + F3, log in, "sudo systemctl restart gdm3", choose Ubuntu.
   For your own PC, change: the weather city (caelestia/shell.json, gammastep/config.ini) and the apps
   (caelestia/hypr-vars.lua), all in ~/.config. See "Adapt these values" in AGENTS.md.
   Not in this repo: wallpapers (~/Pictures/Wallpapers), app logins, monitor layout.
EOF
}

main() {
    local steps=() leds=0 step answer
    while (( $# )); do
        case $1 in
            --dry-run) dry=1 ;;
            --leds) leds=1 ;;
            safety|hyprland|apps|nix|config|dots|leds|check) steps+=("$1") ;;
            -h|--help) sed -n '2,/^set /{/^#/s/^# \{0,1\}//p}' "$0"; exit ;;
            *) die "Unknown option or step: $1 (see --help)" ;;
        esac
        shift
    done
    if (( ! ${#steps[@]} )); then
        steps=("${default_steps[@]}")
        (( ! leds )) || steps=("${steps[@]:0:${#steps[@]}-1}" leds check)
    elif (( leds )); then
        steps+=(leds)
    fi

    preflight
    for step in "${steps[@]}"; do
        say "$step"
        if (( ! dry )) && [[ $step != check ]]; then
            read -rp "Run this step? [Y]es, [s]kip, [q]uit: " answer
            case ${answer,,} in s*) continue ;; q*) exit ;; esac
        fi
        "step_$step"
    done
}

main "$@"
