{ lib, pkgs, ... }:
{
  # Smaller alternative to `default.nix` for hosts that are rarely used
  # interactively: the shell, git and a few CLI tools, without the GUI
  # configs, neovim and the long package list. Import one or the other.
  #
  # nix-darwin only. home-manager takes the username and home directory from
  # `users.users` there, and `nixpkgs.*` is left to the host's
  # `home-manager.useGlobalPkgs`.
  imports = [
    ./bat.nix
    ./fish.nix
    ./git.nix
    ./nh.nix
    ./ssh.nix
  ];

  # Pinned for compatibility with older home-manager defaults; bump
  # deliberately after reading the matching release notes.
  home.stateVersion = "24.05";

  home.packages = with pkgs; [
    claude-code
    fzf # used by the fzf-fish plugin (fish.nix)
    jq
    ripgrep
    tmux
  ];

  home.sessionPath = [ "$HOME/.local/bin" ];

  # No neovim here, so point everything at the vim that ships with macOS.
  home.sessionVariables.EDITOR = "vim";
  programs.git.settings.core.editor = lib.mkForce "vim";

  programs = {
    home-manager.enable = true;

    # Also git's credential helper for github.com, which stands in for the
    # 1Password ssh agent on these hosts.
    gh.enable = true;

    # The fish integrations are wired by hand in `fish.nix`; see the note in
    # `default.nix`.
    direnv = {
      enable = true;
      enableFishIntegration = false;
      nix-direnv.enable = true;
    };

    starship = {
      enable = true;
      enableFishIntegration = false;
    };

    zoxide = {
      enable = true;
      enableFishIntegration = false;
    };
  };

  xdg.enable = true;
  xdg.configFile."starship.toml".source = ../../../starship.toml;

  home.file = {
    ".tmux.conf".source = ../../../tmux.conf;
    # tmux.conf hard-codes this path as the default shell.
    ".local/bin/fish".source = "${pkgs.fish}/bin/fish";
  };
}
