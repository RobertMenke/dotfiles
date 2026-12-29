{ lib, ... }:
{
  # NOTE: like `myConfig.windowManager`, this is the *darwin-level* `myConfig`,
  # distinct from the home-manager-level one in modules/home/options.nix.
  options.myConfig.headless = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Whether this host is rarely used graphically. Skips the system-wide
      rustup, go and terminal font (modules/darwin/default.nix); projects that
      need a toolchain can bring their own through direnv.
    '';
  };
}
