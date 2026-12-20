{
  system = {
    hostName = "snowcone";
    userName = "user"; # Defaults to "user"
    userPwd = "snowcone"; # Initial password for user
    gpu = "none"; # [nvidia|amd|intel|none]; defaults to none
    timeZone = "America/Los_Angeles"; # Ex: [America/Chicago]
    mediaDir = "/data"; # Media directory
    downloadDir = "/data"; # Download directory; defaults to `mediaDir` value
  };
  #
  apps = {
    # media server
    mediaApp = "both"; # [plex|jellyfin|both]
    # nginx config
    nginx = {
      enable = false;
    };
    # SMB config
    smb = {
      enable = false;
    };
    # NFS config
    nfs = {
      enable = false;
    };
    # Sandbox VM (qkqemu?)
    sandbox = {
      enable = false;
    };
    # Docker config
    docker = {
      enable = false;
    };
  };
}
