{
  description = "Caelestia CLI + shell: two Ubuntu fixes, window switcher, clipboard with images, real app icons in the bar";

  inputs.cli.url = "github:caelestia-dots/cli/fdb3e47038c77ec8e7bb6010ffbcae00501d420b";
  # git.outfoxxed.me asks for a login since Dec 2026; the GitHub mirror has the same commit with the same hash
  inputs.cli.inputs.caelestia-shell.inputs.quickshell.url = "github:quickshell-mirror/quickshell/9b0f339b19057f4731bf3b48293307d7ef241671";
  inputs.cli.inputs.caelestia-shell.inputs.quickshell.inputs.nixpkgs.follows = "cli/caelestia-shell/nixpkgs";

  outputs = {cli, ...}: let
    system = "x86_64-linux";
    pkgs = cli.inputs.nixpkgs.legacyPackages.${system};

    # Use the distro's nmcli: the Nix one is newer than Ubuntu's NetworkManager and connecting fails
    systemNmcli = pkgs.writeShellScriptBin "nmcli" ''exec /usr/bin/nmcli "$@"'';

    # host-env.patch: apps started from the launcher drop the shell's Nix libraries, else they lose OpenGL on 24.04
    # switcher.patch: Alt + Tab popup with window previews. clipboard.patch: Super + V popup with image previews
    # (data from ~/.local/bin/clipboard). bar-app-icons-only.patch: each window's own app icon in the bar
    # hover-delay.patch: edge panels and bar menus open after a rest or a click (times in ../hover-delay.json)
    # launcher-crash.patch: typing in the launcher no longer crashes the shell when the results change order
    # clock-calendar.patch: click the bar's clock for an analog clock and a calendar
    # horizontal-bar.patch: bar on any screen edge, named in ../bar-position. Adapted from
    # github.com/caelestia-dots/shell/pull/2076 by alper-han; goes after those, it builds on them
    # workspace-size.patch: bigger, longer workspaces in a horizontal bar (sizes in ../workspace-size.json)
    # popout-grace.patch: bar menus don't close when the pointer reaches them before they finish opening
    # fprint-resume.patch: the lock screen looks for fingerprints again after the laptop wakes up
    # monitor-strips.patch: one strip of workspaces per monitor, side by side (10 workspaces each, see hypr-user.lua)
    shell = (cli.inputs.caelestia-shell.packages.${system}.default.override {networkmanager = systemNmcli;}).overrideAttrs (old: {
      patches = (old.patches or []) ++ [./switcher.patch ./clipboard.patch ./bar-app-icons-only.patch ./hover-delay.patch ./clock-calendar.patch ./launcher-crash.patch ./host-env.patch ./horizontal-bar.patch ./workspace-size.patch ./popout-grace.patch ./fprint-resume.patch ./monitor-strips.patch];
      # Fingerprint unlock: the lock screen looks for this module at a path that only exists on NixOS
      postPatch = (old.postPatch or "") + ''
        substituteInPlace assets/pam.d/fprint --replace-fail /run/current-system/sw/lib/security/pam_fprintd.so ${pkgs.fprintd}/lib/security/pam_fprintd.so
      '';
    });
  in {
    packages.${system} = {
      default = cli.packages.${system}.with-shell.override {caelestia-shell = shell;};
      swappy = pkgs.swappy; # screenshot editor, not in Ubuntu 24.04
      xwayland = pkgs.xwayland; # Ubuntu 24.04's has no explicit sync; started by ~/.local/bin/Xwayland
    };
  };
}
