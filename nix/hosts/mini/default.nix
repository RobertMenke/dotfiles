# Mostly headless Mac mini (M4, 16 GB / 256 GB) on the Smart Home VLAN at
# 192.168.20.10. Runs Home Assistant OS in a UTM virtual machine, is the
# Tailscale subnet router for that VLAN, and is occasionally a development
# machine driven from the Claude mobile app.
#
# FileVault is off so the VM comes back after a power cut, which means anyone
# holding the machine can read its disk. Keep secrets off it.
#
# -----------------------------------------------------------------------------
# By-hand steps, deliberately not managed here
# -----------------------------------------------------------------------------
#
#   Before the first switch:
#     * Create the macOS accounts, then check the names and uid below.
#
#   System Settings:
#     * Users & Groups → automatic login, for the account that runs the VM.
#       Needs FileVault off.
#     * Energy → "Start up when power is connected": Always.
#     * General → Software Update → turn off automatic macOS updates. Install
#       them by hand while at home, since they reboot the machine.
#
#   Tailscale (nix runs the daemon, the login is interactive):
#     * sudo tailscale up --ssh --advertise-routes=192.168.20.0/24
#     * In the admin console, approve the route and turn off key expiry for
#       this machine only.
#
#   Home Assistant:
#     * Install UTM and the Home Assistant OS VM in the automatic-login
#       account, with bridged networking over Ethernet. Set UTM to open at
#       login and the VM to start automatically.
#
#   Development account:
#     * gh auth login, with a token limited to the repositories it needs.
#
#   Plain ssh (the local fallback; Tailscale SSH doesn't need this):
#     * Password login is off, so add a public key to ~/.ssh/authorized_keys.
#
#   NextDNS linked IP (optional, see the launchd job below):
#     * sudo install -m 600 /dev/null /etc/nextdns-link-url
#     * sudo vim /etc/nextdns-link-url    # paste the link URL, nothing else
# -----------------------------------------------------------------------------
{ pkgs, ... }:
let
  # PLACEHOLDERS until the mini is set up. This is the only place its macOS
  # account names appear.
  #
  # adminUser runs `nh darwin switch`, so it must be an administrator. devUser
  # gets the shell, git and Claude Code. To use a separate standard account
  # for development, change devUser and set devUid to match `id -u <name>`.
  adminUser = "robert";
  devUser = adminUser;
  devUid = 501;

  nextdnsUrlFile = "/etc/nextdns-link-url";
in
{
  system.primaryUser = adminUser;

  # nix-darwin only applies `shell` (and other attrs) to users listed here,
  # which also requires a uid matching the existing account.
  users.knownUsers = [ devUser ];

  users.users.${devUser} = {
    uid = devUid;
    name = devUser;
    home = "/Users/${devUser}";
    shell = pkgs.fish;
  };

  myConfig = {
    windowManager = "none";
    headless = true;
  };

  # "Start up when power is connected" is a separate setting; see the by-hand
  # steps above.
  power = {
    sleep.computer = "never";
    restartAfterFreeze = true;
  };

  networking.applicationFirewall.enable = true;

  services.tailscale.enable = true;

  # Keys only. UsePAM stays on (macOS's default), so keyboard-interactive has
  # to be off too or PAM would still offer a password prompt.
  services.openssh = {
    enable = true;
    extraConfig = ''
      PasswordAuthentication no
      KbdInteractiveAuthentication no
    '';
  };

  # Tell NextDNS the home's current public address, so the Kids network keeps
  # its filtering when the ISP changes it. The URL is private: it lives in a
  # root-only file outside the repo, and goes to curl over stdin so it never
  # shows up in `ps`. Without the file the job does nothing.
  launchd.daemons.nextdns-link-ip = {
    script = ''
      [ -r ${nextdnsUrlFile} ] || exit 0
      url=
      read -r url < ${nextdnsUrlFile} || true
      [ -n "$url" ] || exit 0
      printf 'url = "%s"\n' "$url" \
        | /usr/bin/curl --silent --output /dev/null --proto =https --max-time 30 --config -
    '';
    serviceConfig = {
      RunAtLoad = true;
      StartInterval = 300;
    };
  };

  home-manager = {
    # Reuse the system pkgs (overlays, allowUnfree) from lib/mkDarwin.nix.
    useGlobalPkgs = true;

    users.${devUser} = {
      imports = [ ../../modules/home/minimal.nix ];

      myConfig = {
        user = {
          username = devUser;
          fullName = "Robert Menke";
          email = "robert.b.menke@gmail.com";
        };
        host = {
          role = "personal";
          isDarwin = true;
        };
        # Nobody is at the screen to approve 1Password prompts.
        onePassword.enable = false;
      };
    };
  };
}
