#!/bin/bash
# =============================================================================
#  Bootstrap a factory-fresh Mac mini into the `mini` host of this flake
# =============================================================================
#
#  Installs Nix, clones this repo to ~/dotfiles and applies
#  `darwinConfigurations.mini`. That one switch brings in everything else:
#  nix-darwin, home-manager, nh, fish, git, gh, Claude Code, Tailscale, plus
#  the power, firewall and ssh settings. Safe to rerun; finished steps are
#  skipped.
#
#  Homebrew and Apple's Command Line Tools are not needed.
#
#  -----------------------------------------------------------------------------
#  1. In Setup Assistant, on the mini, with a display and keyboard attached
#  -----------------------------------------------------------------------------
#
#    * Don't transfer data from another Mac.
#    * Name the first account to match `adminUser` in ./default.nix (`robert`).
#      The first account gets uid 501, which is what that file expects.
#    * Skip signing in to an Apple Account. Nothing here needs one.
#    * Say no to FileVault if asked. It rules out automatic login.
#
#    Then install every update in System Settings → General → Software Update.
#    macOS 26.5 is the oldest version with the power setting used below.
#
#  -----------------------------------------------------------------------------
#  2. Run this script
#  -----------------------------------------------------------------------------
#
#    In Terminal on the mini itself, not over ssh, because macOS asks for
#    permission in a dialog when nix-darwin changes the login shell. Click
#    Allow. If you miss it, just run the script again.
#
#      curl -fsSLO https://raw.githubusercontent.com/RobertMenke/dotfiles/main/nix/hosts/mini/bootstrap.sh
#      bash bootstrap.sh
#
#    To use a branch that isn't merged yet, put its name in the URL in place
#    of `main` and run `DOTFILES_REF=<branch> bash bootstrap.sh`.
#
#  -----------------------------------------------------------------------------
#  3. Settings to change by hand, so it runs as a server
#  -----------------------------------------------------------------------------
#
#    All in System Settings. macOS has no supported way to script these.
#
#    a. Privacy & Security → FileVault: Off.
#         If it was on, wait for decryption to finish. The disk is then
#         readable by anyone holding the mini, so keep it somewhere locked and
#         keep personal files off it.
#
#    b. Users & Groups → "Automatically log in as": the account that runs the
#       Home Assistant VM. It asks for that account's password.
#         If the menu is greyed out, FileVault is still on.
#
#    c. Energy → "Start up when power is connected": Always.
#         Turns the mini on when it's plugged in and after a power cut.
#         https://support.apple.com/125517
#
#    d. General → Software Update → (i) → "Install macOS updates": Off.
#         Updates restart the mini, so install them by hand while at home.
#
#    e. General → About → Name: `mini`. Tailscale uses it as the device name.
#
#    Already set by nix, so leave alone: never sleep, restart after a freeze,
#    the firewall, and Remote Login (ssh, keys only).
#
#  -----------------------------------------------------------------------------
#  4. Check it
#  -----------------------------------------------------------------------------
#
#      bash ~/dotfiles/nix/hosts/mini/bootstrap.sh check
#
#    Then the real test: shut the mini down, unplug it, wait 30 seconds and
#    plug it back in. It should reach the desktop without being touched.
#
#  -----------------------------------------------------------------------------
#  5. Afterwards
#  -----------------------------------------------------------------------------
#
#    * Tailscale, Home Assistant and Claude Remote Control: see the by-hand
#      steps in ./default.nix.
#    * GitHub: `gh auth login`, with a token limited to the repos it needs.
#    * Later changes: `nh darwin switch ~/dotfiles/nix -H mini`
#
# =============================================================================
set -euo pipefail

repo_url=https://github.com/RobertMenke/dotfiles.git
repo_ref=${DOTFILES_REF:-main}
repo_dir=$HOME/dotfiles
flake=$repo_dir/nix
host=mini
nix_installer_url=https://channels.nixos.org/nix-latest/nix-installer
nix_profile=/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh

# Used for this script only. The `mini` config turns flakes on for good.
export NIX_CONFIG="extra-experimental-features = nix-command flakes"

say() { printf '\n==> %s\n' "$*"; }
die() {
  printf '\nerror: %s\n' "$*" >&2
  exit 1
}

require_fresh_mini() {
  # `uname -m` says x86_64 under Rosetta, and the Nix installer would believe it.
  [[ $(sysctl -n sysctl.proc_translated 2>/dev/null) != 1 ]] ||
    die "this Terminal is running under Rosetta. Turn that off in Terminal's Get Info window"
  [[ $(uname -sm) == "Darwin arm64" ]] || die "this needs a Mac with Apple silicon"
  # Applying the `mini` host to the wrong Mac would replace its whole config.
  system_profiler SPHardwareDataType | grep -q 'Model Name: Mac mini' ||
    die "this isn't a Mac mini, so I'm not applying the mini config to it"
  [[ $EUID -ne 0 ]] || die "run this as your normal account, without sudo"
  id -Gn | tr ' ' '\n' | grep -qx admin || die "$(id -un) is not an administrator"
  [[ $(launchctl managername) == Aqua ]] ||
    die "run this in Terminal on the mini itself, not over ssh"
}

load_nix() {
  # The profile script reads unset variables.
  set +u
  # shellcheck disable=SC1090
  [[ ! -e $nix_profile ]] || . "$nix_profile"
  set -u
}

install_nix() {
  load_nix
  if command -v nix >/dev/null; then
    say "Nix is already installed: $(nix --version)"
    return
  fi

  say "Installing Nix. It shows its plan and asks before changing anything"
  local installer
  installer=$(mktemp)
  # Saved to a file, not piped, so the installer can read your answers.
  curl --proto '=https' --tlsv1.2 -fsSL "$nix_installer_url" -o "$installer"
  sh "$installer" install
  rm -f "$installer"

  load_nix
  command -v nix >/dev/null || die "Nix isn't on the PATH. Open a new Terminal window and rerun"
}

clone_repo() {
  if [[ -e $repo_dir ]]; then
    [[ -e $flake/hosts/$host/default.nix ]] ||
      die "$repo_dir exists but has no '$host' host. Switch it to the right branch, or move it away"
    say "Using the existing checkout at $repo_dir"
    return
  fi

  say "Cloning $repo_url ($repo_ref) to $repo_dir"
  # git from nixpkgs: on a fresh Mac, /usr/bin/git only offers to install
  # Apple's Command Line Tools. https needs no key, since the repo is public.
  nix shell nixpkgs#git --command git clone --branch "$repo_ref" "$repo_url" "$repo_dir"
  [[ -e $flake/hosts/$host/default.nix ]] ||
    die "branch '$repo_ref' has no '$host' host. Remove $repo_dir and set DOTFILES_REF"
}

# Prints "<name> <uid>" for each real account the config manages.
configured_accounts() {
  # shellcheck disable=SC2016
  nix eval --raw "$flake#darwinConfigurations.$host.config" --apply '
    c:
    let
      people = builtins.filter (u: builtins.match "_?nixbld.*" u == null) c.users.knownUsers;
    in
    builtins.concatStringsSep "\n" (map (u: "${u} ${toString c.users.users.${u}.uid}") people) + "\n"
  '
}

check_accounts() {
  say "Checking that the config's account names match this Mac"
  local admin accounts name uid actual
  admin=$(nix eval --raw "$flake#darwinConfigurations.$host.config.system.primaryUser")
  [[ $admin == "$(id -un)" ]] ||
    die "you are '$(id -un)', but the config's adminUser is '$admin'. Edit $flake/hosts/$host/default.nix"

  accounts=$(configured_accounts)
  while read -r name uid; do
    actual=$(id -u "$name" 2>/dev/null) ||
      die "the config manages '$name', which doesn't exist here. Create it in System Settings → Users & Groups"
    [[ $actual == "$uid" ]] ||
      die "'$name' has uid $actual, but the config says $uid. Edit $flake/hosts/$host/default.nix"
  done <<<"$accounts"
}

# nix-darwin refuses to replace files in /etc that it doesn't recognise, and
# it doesn't know every version of the ones the Nix installer writes. Move
# those aside under the name nix-darwin itself uses for backups. Anything else
# unexpected is left for nix-darwin to stop on.
moved_aside=()
move_installer_files_aside() {
  local system=$1 file
  for file in /etc/nix/nix.conf /etc/bashrc /etc/zshrc; do
    if [[ -e $system$file && -f $file && ! -L $file && ! -e $file.before-nix-darwin ]]; then
      echo "Backing up $file to $file.before-nix-darwin"
      sudo mv "$file" "$file.before-nix-darwin"
      moved_aside+=("$file")
    fi
  done
}

restore_installer_files() {
  local file
  # The odd expansion keeps macOS's bash 3.2 happy when the array is empty.
  for file in ${moved_aside[@]+"${moved_aside[@]}"}; do
    [[ -e $file ]] || sudo mv "$file.before-nix-darwin" "$file"
  done
}

apply_config() {
  say "Building the '$host' configuration. The first time downloads a few GB"
  local system
  system=$(nix build --no-link --print-out-paths "$flake#darwinConfigurations.$host.system")

  say "Applying it. Enter your password, and click Allow if macOS asks"
  move_installer_files_aside "$system"
  # git and nh at the versions this flake pins.
  if ! nix shell --inputs-from "$flake" nixpkgs#git nixpkgs#nh \
    --command nh darwin switch "$flake" -H "$host"; then
    restore_installer_files
    die "the switch failed. Fix the message above and rerun this script"
  fi
}

ok() { printf '  ok     %s\n' "$*"; }
todo() {
  printf '  TO DO  %s\n' "$*"
  todos=$((todos + 1))
}

# Read-only. Works on any Mac.
check_settings() {
  local todos=0 version major minor user
  say "Server settings"

  version=$(sw_vers -productVersion)
  IFS=. read -r major minor _ <<<"$version"
  if ((major > 26 || (major == 26 && ${minor:-0} >= 5))); then
    ok "macOS $version"
  else
    todo "macOS $version is too old for 'Start up when power is connected'. Update to 26.5 or later"
  fi

  if [[ $(fdesetup status) == "FileVault is Off."* ]]; then
    ok "FileVault is off"
  else
    todo "Turn FileVault off and let it finish: Privacy & Security → FileVault"
  fi

  if user=$(defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null); then
    ok "Logs in automatically as $user"
  else
    todo "Turn on automatic login: Users & Groups"
  fi

  if pmset -g custom | awk '$1 == "sleep" && $2 != 0 { bad = 1 } END { exit bad }'; then
    ok "Never sleeps"
  else
    todo "The Mac can still sleep. Nix sets this, so apply the config again"
  fi

  if [[ $(defaults read /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates 2>/dev/null) == 0 ]]; then
    ok "macOS updates wait for you"
  else
    todo "Turn off 'Install macOS updates': General → Software Update → (i)"
  fi

  if command -v tailscale >/dev/null && tailscale ip -4 >/dev/null 2>&1; then
    ok "Tailscale is connected"
  else
    todo "Sign in to Tailscale: see the by-hand steps in nix/hosts/$host/default.nix"
  fi

  if claude auth status >/dev/null 2>&1; then
    ok "Claude Code is signed in"
  else
    todo "Sign in to Claude Code: claude auth login"
  fi

  if launchctl print "gui/$(id -u)/org.nix-community.home.claude-remote-control" 2>/dev/null |
    grep -q 'state = running'; then
    ok "Claude Remote Control is running"
  else
    todo "Claude Remote Control isn't running: see ~/Library/Logs/claude-remote-control.log"
  fi

  echo "  LOOK   Energy → 'Start up when power is connected' must be Always. This can't read it"

  if ((todos > 0)); then
    printf '\n%s left. Section 3 at the top of this script explains each setting.\n' "$todos"
  else
    printf '\nNow test it: shut down, unplug, wait 30 seconds and plug it back in.\n'
  fi
}

main() {
  case ${1:-install} in
  install)
    require_fresh_mini
    install_nix
    clone_repo
    check_accounts
    apply_config
    say "Done. Open a new Terminal window to get the new shell and tools"
    check_settings
    ;;
  check) check_settings ;;
  *) die "usage: bootstrap.sh [install|check]" ;;
  esac
}

# Lets the functions be sourced and tested on their own.
if [[ ${BASH_SOURCE[0]:-$0} == "$0" ]]; then
  main "$@"
fi
