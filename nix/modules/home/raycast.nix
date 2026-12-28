{
  config,
  lib,
  ...
}:
let
  scriptDir = "${config.xdg.configHome}/raycast/scripts";
in
{
  # Raycast script commands. Raycast has no documented way to register a script
  # directory from a file, so do this once per machine:
  #   Raycast Settings → Extensions → + → Add Script Directory
  #   → ~/.config/raycast/scripts
  #
  # An activation script rather than xdg.configFile because Raycast is not
  # managed by nix: whether it is installed is only known at switch time.
  # Copies rather than symlinks so the directory picked in Raycast never
  # resolves to a /nix/store path that goes stale on the next switch.
  config = lib.mkIf config.myConfig.host.isDarwin {
    home.activation.raycastScripts = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [[ -d /Applications/Raycast.app || -d "$HOME/Applications/Raycast.app" ]]; then
        run mkdir -p ${lib.escapeShellArg scriptDir}
        run install -m 0755 ${../../../raycast/restart-yabai.sh} ${lib.escapeShellArg "${scriptDir}/restart-yabai.sh"}
      else
        verboseEcho "Raycast is not installed; skipping script commands"
      fi
    '';
  };
}
