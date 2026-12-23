{
  system = {
    hostName = "snowcone";
    userName = "user"; # Defaults to "user"
    userPwd = "snowcone"; # Initial password for user
    # ssh.authorizedKeys = [ "ssh-ed25519 AAAA... you@laptop" ]; # turns off SSH password login
    # autoUpgrade = { enable = true; repo = "github:you/snowcone-fleet#snowcone"; }; # also used by nixos-refresh/nixos-stage
    # splash.enable = false; # hide the login splash (users can also `touch ~/.hushlogin`)
    gpu = "none"; # [nvidia|amd|intel|none]; defaults to none
    timeZone = "America/Los_Angeles"; # Ex: [America/Chicago]
    # hostId = "8425e349"; # 8 hex chars, unique per machine; required for zfs (the installer generates one)
    #
    # Where media and downloads live. Leave `device` null for a plain folder on
    # whichever disk already holds the path (root disk, or the media disk).
    storage = {
      media = {
        path = "/nas";
        #device = null;
        device = { fsType = "btrfs"; source = "/dev/disk/by-label/media"; }; # [btrfs|xfs|ext4|zfs|ntfs|exfat]
        # device = { fsType = "zfs"; source = "tank/media"; };                 # zfs: pool or dataset
      };
      downloads = {
        path = "/nas/downloads"; # under the media path = shares the media disk
        device = null;
        # path = "/cache";
        # device = { fsType = "xfs"; source = "/dev/disk/by-label/cache"; };  # xfs suits a torrent cache
      };
    };
  };
  #
  apps = {
    # media server
    mediaApp = "both"; # [plex|jellyfin|both]
    # jellyfinPassword = "snowcone"; # Jellyfin admin (username = userName), also signs Seerr in; change it in Jellyfin
    trackers = false; # Sonarr/Radarr/Lidarr/Seerr/Prowlarr/Flaresolverr
    # trackersPassword = "snowcone"; # first Sonarr/Radarr/Lidarr/Prowlarr login (username = userName); change it in each app
    # trackersPublicIndexers = true; # add all public en-US (non-XXX) torrent indexers to Prowlarr, tagged flaresolverr
    # Torrents, optionally through a split-tunnel WireGuard VPN (only qBittorrent uses it)
    downloader = {
      qBittorrent = {
        enable = false;
        # webUIPassword = "snowcone"; # plain text of the WebUI password, for Sonarr/Radarr/Lidarr/Prowlarr
        # authBypassSubnets = [ "192.168.1.0/24" ]; # skip the WebUI login from these
        # torrentingPort = 57386;
        # activeDownloads = 4; # -1 = no limit
        # seedRatio = 2;
      };
      wireGuard = {
        enable = false;
        # configFile = ./secrets/wg0.conf.age; # agenix-encrypted wg-quick .conf from your provider
      };
    };
    # nginx reverse proxy: <app>.<domainName> for every enabled app, LAN-only by default
    nginx = {
      enable = false;
      # domainName = "home.example.com"; # point *.home.example.com at this machine in DNS
      # homepage = true; # links page on the bare domain / IP
      # sites = { homeassistant = "http://127.0.0.1:8123"; }; # extra sites
      # externalEndpoints = [ "jellyfin.home.example.com" ]; # reachable from the internet
      # hardening = { loginRate = "10r/m"; fail2ban = true; }; # on by default for externalEndpoints
      # acme = {
      #   email = "you@example.com";
      #   dnsProvider = "cloudflare"; # wildcard cert, HTTPS everywhere
      #   credentialsFile = ./secrets/acme-dns.age; # agenix env file: CF_DNS_API_TOKEN=...
      # };
    };
    # SMB config (Windows file sharing, shows up under Network in Explorer)
    smb = {
      enable = false;
      shares = [
        # { name = "Media"; path = "/nas/media"; access = "ro"; guest = true; }
        # { name = "Backup"; path = "/nas/backup"; access = "rw"; allowed = [ "192.168.1.0/24" ]; }
      ];
    };
    # NFS config (NFSv4, TCP 2049)
    nfs = {
      enable = false;
      shares = [
        # { path = "/nas/media"; allowed = [ "192.168.1.0/24" ]; access = "ro"; }
        # { path = "/nas/backup"; allowed = [ "192.168.1.20" ]; access = "rw"; }
      ];
    };
    # Sandbox VM (qkqemu?)
    sandbox = {
      enable = false;
    };
    # Docker config (daemon + CLI, user in docker group)
    docker = {
      enable = false;
      # autoPrune = { enable = true; dates = "weekly"; }; # docker system prune (keeps volumes)
      # registryMirrors = [ "https://mirror.gcr.io" ];   # Docker Hub pull-through mirrors
      # insecureRegistries = [ "192.168.1.10:5000" ];     # HTTP / self-signed registries
    };
    # AdGuard Home (ad-blocking DNS). Point your router's DNS at this machine.
    adguard = {
      enable = false;
      # webPort = 3000;
      # passwordHash = "$2b$10$..."; # bcrypt, from `mkpasswd -m bcrypt`. Default password: snowcone
      # upstreams = [ "https://dns.quad9.net/dns-query" "https://cloudflare-dns.com/dns-query" ];
    };
  };
}
