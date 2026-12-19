{ }: {
  snowcone = {
    builder = {
      hostName = "";
      userName = ""; # Defaults to "user"
      userPwd = ""; # Password for user
      gpu = ""; # [nvidia|amd|intel|none]; defaults to none
      timeZone = ""; # Ex: [America/Los_Angeles]
      mediaDir = ""; # Media directory
      downloadDir = ""; # Download directory; defaults to `mediaDir` value
    };
    #
    apps = {
      mediaApp = "";  # [plex|jellyfin|both]
      #nginx = {};    # enables config for the proxy
      #smb = {};      # SMB config
      #nfs = {};      # NFS config
      #snadbox = {}   # Sandbox VM (qkqemu)
    };
  };
  #
  # Custom configurations
  #
}
