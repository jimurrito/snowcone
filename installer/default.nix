#
# Live CD additions: ships `snowcone-install` and launches it on tty1 login.
#
{ lib, pkgs, ... }:
let
  snowcone-install = pkgs.callPackage ./package.nix { liveRootPassword = rootPassword; };
  #
  # Root password for SSH into the live CD (the console logs in automatically).
  # It's public - anyone on the same network can log in while the live CD runs.
  rootPassword = "snowcone";
in
{
  environment.systemPackages = [ snowcone-install ];
  #
  # The installer evaluates flakes
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  #
  # NetworkManager so `nmtui` can set up wifi from inside the installer
  networking.wireless.enable = lib.mkForce false;
  networking.networkmanager.enable = true;
  #
  # SSH: the installation profile already runs sshd with root login allowed, but root's
  # password is empty and sshd rejects empty passwords. Give root a known one instead.
  users.users.root = {
    initialHashedPassword = lib.mkForce null;
    initialPassword = rootPassword;
  };
  services.openssh.enable = true;
  #
  # Partitioning needs root; log straight in as root and start the installer on tty1.
  # Other ttys (alt+F2...) get a plain root shell for debugging.
  services.getty.autologinUser = lib.mkForce "root";
  services.getty.helpLine = ''

    Run `snowcone-install` to (re)start the snowcone installer.
    SSH: ssh root@<this machine's IP>   password: ${rootPassword}
  '';
  programs.bash.loginShellInit = ''
    if [ "$(tty)" = /dev/tty1 ] && [ -z "''${SNOWCONE_NO_AUTOSTART:-}" ]; then
      snowcone-install || true
      echo
      echo "Dropped to a root shell. Run 'snowcone-install' to start again."
    fi
  '';
}
