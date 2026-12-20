{ user, ... }:
let
  # makes filesystem bind
  mkFSBind = mnt: dev: {
    ${mnt} = {
      device = dev;
      fsType = "none";
      options = [ "bind" ];
    };
  };
in
{
  # make sure to add an SMB credential
  # `smbpasswd -a <my_user>`
  users = {
    groups.smbusers = { };
    users.${user}.extraGroups = [ "smbusers" ];
  };
  #
  # SMB maps
  fileSystems =
    # <Public Shares>
    mkFSBind "/smb/public/media" "/disks/raid/media"
    // mkFSBind "/smb/public/storage" "/disks/raid/storage"
    // mkFSBind "/smb/public/downloads" "/disks/downloads"
    # <Private Shares>
    // mkFSBind "/smb/private/raid" "/disks/raid"
    // mkFSBind "/smb/private/compute" "/disks/compute"
    // mkFSBind "/smb/private/downloads" "/disks/downloads";
  #
  #
  services = {
    # This enables (Samba) hosts, like your local NAS device,
    # to be found by Web Service Discovery Clients like Windows
    # Uses TCP:5357, UDP:3702
    samba-wsdd = {
      enable = true;
      openFirewall = true;
    };
    # Samba (smbd) config
    # Uses port TCP:445
    samba = {
      enable = true;
      openFirewall = true;
      settings = {
        global = {
          "security" = "user";
          "guest account" = "nobody";
          "map to guest" = "bad user";
        };
        # SMB Shares
        Public = {
          comment = "Public RO access to the raid array";
          available = "yes";
          path = "/smb/public";
          "guest ok" = "yes";
          "read only" = "yes";
          browsable = "yes";
        };
        Private = {
          comment = "Private (authenticated) RW access to the raid array";
          available = "yes";
          path = "/smb/private";
          "valid users" = "@smbusers";
          "write list" = "@smbusers";
          browsable = "yes";
          # FS Permissons (FS level settings overide this)
          "create mask" = "0660"; # rw-rw----
          "directory mask" = "0770";
        };
      };
    };
  };
}
