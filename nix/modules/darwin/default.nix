{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.myConfig) headless;
in
{
  # System-level config that's identical across hosts. Per-host bits
  # (system.primaryUser, users.users.<name>, ids.gids.nixbld) live in
  # hosts/<name>/default.nix.

  # Window manager. Defaults to AeroSpace on every host; override with
  # `myConfig.windowManager = "yabai"` in a host file.
  imports = [
    ./options.nix
    ./window-manager.nix
  ];

  environment.systemPackages = lib.optionals (!headless) (
    with pkgs;
    [
      rustup
      go
    ]
  );

  nix.package = pkgs.nix;
  nix.settings.experimental-features = "nix-command flakes";

  programs.zsh.enable = false;
  programs.fish.enable = true;
  # Register fish in /etc/shells so it can be a login shell.
  environment.shells = [ pkgs.fish ];

  # Used for backwards compatibility, please read the changelog before changing.
  # $ darwin-rebuild changelog
  system.stateVersion = 5;

  nixpkgs.hostPlatform = "aarch64-darwin";

  fonts.packages = lib.optionals (!headless) [ pkgs.nerd-fonts.jetbrains-mono ];
}
