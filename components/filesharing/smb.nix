#
# SMB (Windows file sharing), shares from `settings.apps.smb.shares`.
#
# Discovery: wsdd makes the server show up under Network in Windows Explorer (WS-Discovery),
# nmbd answers NetBIOS name lookups so `\\<hostName>` resolves.
#
# Login is the built-in user. Its SMB password is separate from the Linux one: it is set to
# userPwd the first time, then left alone so `smbpasswd` changes stick.
#
# Ports: TCP 139/445, UDP 137/138 (samba), TCP 5357 + UDP 3702 (wsdd)
#
{
  lib,
  pkgs,
  config,
  settings,
  ...
}:
let
  smbCfg = settings.apps.smb;
  user = settings.system.userName;
  pwd = settings.system.userPwd;
  samba = config.services.samba.package;
  #
  mkShare = share: {
    name = share.name;
    value = {
      path = share.path;
      browseable = "yes";
      "hosts allow" = lib.concatStringsSep " " share.allowed;
      # Read-only for everyone except `write list`
      "read only" = "yes";
      "guest ok" = if share.guest then "yes" else "no";
      # New files land as <user>:media so the media apps can use them
      "force group" = "media";
      "create mask" = "0664";
      "directory mask" = "2775";
    }
    // lib.optionalAttrs (share.access == "rw") { "write list" = user; }
    # Guests log in as `nobody`, so only restrict users on non-guest shares
    // lib.optionalAttrs (!share.guest) { "valid users" = user; };
  };
in
{
  services.samba = {
    enable = true;
    openFirewall = true;
    nmbd.enable = true;
    settings = {
      global = {
        workgroup = "WORKGROUP";
        "server string" = settings.system.hostName;
        security = "user";
        "server min protocol" = "SMB2_10";
        # Unknown usernames fall back to guest (only matters on guest shares)
        "map to guest" = "bad user";
        "guest account" = "nobody";
        # No printers
        "load printers" = "no";
        printing = "bsd";
        "printcap name" = "/dev/null";
        "disable spoolss" = "yes";
      };
    }
    // lib.listToAttrs (map mkShare smbCfg.shares);
  };
  #
  # Shows up under Network in Windows Explorer
  services.samba-wsdd = {
    enable = true;
    openFirewall = true;
  };
  #
  # First-boot setup: create missing share folders, give the built-in user an SMB password
  systemd.services.snowcone-smb-setup = {
    description = "Create SMB share folders and the initial SMB password";
    wantedBy = [ "samba-smbd.service" ];
    before = [ "samba-smbd.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    path = [
      samba
      pkgs.coreutils
    ];
    script = ''
      ${lib.concatMapStrings (share: ''
        [ -d ${lib.escapeShellArg share.path} ] || install -d -o ${user} -g media -m 2775 ${lib.escapeShellArg share.path}
      '') smbCfg.shares}
      if ! pdbedit -L -u ${user} >/dev/null 2>&1; then
        printf '%s\n%s\n' ${lib.escapeShellArg pwd} ${lib.escapeShellArg pwd} | smbpasswd -a -s ${user}
      fi
    '';
  };
}
