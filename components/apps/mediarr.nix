/*
  | Sonarr | Radarr | Lidarr | Seerr | Prowlarr | Flaresolverr |
  |  8989  |  7878  |  8686  |  5055 |   9696   |     8191     |
*/
{
  lib,
  pkgs,
  config,
  settings,
  ...
}:
let
  pathpkgs = with pkgs; [
    ffmpeg
    bash
  ];
  #
  user = settings.system.userName;
  mediaPath = settings.system.storage.media.path;
  downloader = settings.apps.downloader;
  # Library folders, one per app
  rootFolders = {
    sonarr = "${mediaPath}/tv";
    radarr = "${mediaPath}/movies";
    lidarr = "${mediaPath}/music";
  };
  #
  # What mediarr-presets.sh sets up (see that file)
  local = port: "http://127.0.0.1:${toString port}";
  presetsConfig = pkgs.writeText "mediarr-presets.json" (
    builtins.toJSON {
      apps = {
        sonarr = {
          url = local config.services.sonarr.settings.server.port;
          configXml = "${config.services.sonarr.dataDir}/config.xml";
          rootFolder = rootFolders.sonarr;
        };
        radarr = {
          url = local config.services.radarr.settings.server.port;
          configXml = "${config.services.radarr.dataDir}/config.xml";
          rootFolder = rootFolders.radarr;
        };
        lidarr = {
          url = local config.services.lidarr.settings.server.port;
          configXml = "${config.services.lidarr.dataDir}/config.xml";
          rootFolder = rootFolders.lidarr;
        };
        prowlarr = {
          url = local config.services.prowlarr.settings.server.port;
          configXml = "${config.services.prowlarr.dataDir}/config.xml";
        };
      };
      flaresolverr = "${local config.services.flaresolverr.port}/";
      login = {
        username = user;
        password = settings.apps.trackersPassword;
      };
      qbit =
        if downloader.qBittorrent.enable then
          {
            # With the VPN, qBittorrent lives in a network namespace: reach it on its namespace address
            host =
              if downloader.wireGuard.enable then
                config.vpnNamespaces.snowvpn.namespaceAddress
              else
                "127.0.0.1";
            port = config.services.qbittorrent.webuiPort;
            username = user;
            password = downloader.qBittorrent.webUIPassword;
          }
        else
          null;
    }
  );
  presets = pkgs.writeShellApplication {
    name = "mediarr-presets";
    runtimeInputs = with pkgs; [
      curl
      jq
      gnused
      coreutils
    ];
    text = builtins.readFile ./mediarr-presets.sh;
    # SC2016: $vars in single quotes are jq's. SC2329: functions are called through `step`.
    excludeShellChecks = [
      "SC2016"
      "SC2329"
    ];
  };
  appUnits = map (a: "${a}.service") [
    "sonarr"
    "radarr"
    "lidarr"
    "prowlarr"
    "flaresolverr"
  ];
in
{
  # The media group and the built-in user's membership come from common.nix
  #
  # Put FFMPEG into the path for sonarr/radarr
  systemd.services = {
    sonarr.path = pathpkgs;
    radarr.path = pathpkgs;
    #
    # Library folders, qBittorrent, FlareSolverr and Prowlarr's app sync, through the apps' APIs.
    # Adds only what's missing; re-runs on every boot and whenever the presets change.
    mediarr-presets = {
      description = "Preset Sonarr/Radarr/Lidarr/Prowlarr: library folders, qBittorrent, FlareSolverr, indexer sync";
      wants = appUnits;
      after = appUnits ++ lib.optional downloader.qBittorrent.enable "qbittorrent.service";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${lib.getExe presets} ${presetsConfig}";
        StateDirectory = "mediarr-presets"; # which apps' logins were already handled
        TimeoutStartSec = "10min";
        Restart = "on-failure";
        RestartSec = "1min";
      };
    };
  };
  environment.systemPackages = pathpkgs;
  #
  # Library folders (the media path itself comes from storage.nix)
  systemd.tmpfiles.rules = map (p: "d ${p} 2775 ${user} media - -") (lib.attrValues rootFolders);
  #
  #
  services = {
    # TV Tracker
    sonarr = {
      enable = true;
      openFirewall = true;
      group = "media";
      settings.server = {
        port = 8989;
        bindaddress = "*";
      };
    };
    # Movie Tracker
    radarr = {
      enable = true;
      openFirewall = true;
      group = "media";
      settings.server = {
        port = 7878;
        bindaddress = "*";
      };
    };
    # Music Tracker
    lidarr = {
      enable = true;
      openFirewall = true;
      group = "media";
      settings.server = {
        port = 8686;
        bindaddress = "*";
      };
    };
    # Seerr
    seerr = {
      enable = true;
      openFirewall = true;
    };
    # Indexer
    prowlarr = {
      enable = true;
      openFirewall = true;
      settings.server = {
        port = 9696;
        bindaddress = "*";
      };
    };
    # Cloudflare challenge solver
    flaresolverr = {
      enable = true;
      openFirewall = true;
      port = 8191;
    };
  };
}
