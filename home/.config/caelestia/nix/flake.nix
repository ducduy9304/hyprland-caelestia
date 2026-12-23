{
  description = "Caelestia CLI + shell with local patches";

  # Pinned to the installed revision so only the shell's QML gets rebuilt; bump it to upgrade.
  inputs.cli.url = "github:caelestia-dots/cli/fdb3e47038c77ec8e7bb6010ffbcae00501d420b";

  outputs = {cli, ...}: let
    system = "x86_64-linux";
    pkgs = cli.inputs.nixpkgs.legacyPackages.${system};

    # The shell calls nmcli from its PATH. A newer nmcli from Nix sends properties the distro's
    # older NetworkManager daemon rejects (connecting from the panel fails), so use the distro's nmcli.
    systemNmcli = pkgs.writeShellScriptBin "nmcli" ''exec /usr/bin/nmcli "$@"'';

    shell = (cli.inputs.caelestia-shell.packages.${system}.default.override {networkmanager = systemNmcli;}).overrideAttrs (old: {
      patches = (old.patches or []) ++ [./workspace-attention.patch ./bar-clock.patch ./bar-app-name.patch ./notif-icon.patch ./hover-click.patch ./bt-pairing.patch ./switcher.patch ./clipboard.patch ./bar-app-icons.patch ./network-settings.patch ./wifi-password.patch ./host-env.patch];
    });
  in {
    packages.${system}.default = cli.packages.${system}.with-shell.override {caelestia-shell = shell;};
  };
}
