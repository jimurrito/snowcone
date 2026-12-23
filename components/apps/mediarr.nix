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
  # Library folders (shared with Jellyfin)
  folders = import ../libraryFolders.nix mediaPath;
  rootFolders = {
    sonarr = folders.tv;
    radarr = folders.movies;
    lidarr = folders.music;
  };
  #
  # What mediarr-presets.sh sets up (see that file)
  local = port: "http://127.0.0.1:${toString port}";
  presetsConfig = pkgs.writeText "mediarr-presets.json" (
    builtins.toJSON {
      apps = {
        sonarr = {
          port = config.services.sonarr.settings.server.port;
          url = local config.services.sonarr.settings.server.port;
          configXml = "${config.services.sonarr.dataDir}/config.xml";
          rootFolder = rootFolders.sonarr;
        };
        radarr = {
          port = config.services.radarr.settings.server.port;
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
      # Seerr keeps its Radarr/Sonarr servers in here; only written while Seerr is stopped
      seerrSettings = "${lib.removeSuffix "/" config.services.seerr.configDir}/settings.json";
      seerrUrl = local config.services.seerr.port;
      # With Jellyfin on, Seerr is set up by signing in to it with the Jellyfin admin
      jellyfin =
        if config.services.jellyfin.enable then
          {
            port = 8096;
            username = user;
            password = settings.apps.jellyfinPassword;
          }
        else
          null;
      login = {
        username = user;
        password = settings.apps.trackersPassword;
      };
      qbit =
        if downloader.qBittorrent.enable then
          {
            # With the VPN, qBittorrent lives in a network namespace: reach it on its namespace address
            host =
              if downloader.wireGuard.enable then config.vpnNamespaces.snowvpn.namespaceAddress else "127.0.0.1";
            port = config.services.qbittorrent.webuiPort;
            username = user;
            password = downloader.qBittorrent.webUIPassword;
          }
        else
          null;
    }
  );
  # Both scripts share the helpers in mediarr-lib.sh
  mkScript =
    name: file:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = with pkgs; [
        curl
        jq
        gnused
        coreutils
        systemd # mediarr-presets stops Seerr to edit its settings
      ];
      text = builtins.readFile ./mediarr-lib.sh + "\n" + builtins.readFile file;
      # SC2016: $vars in single quotes are jq's. SC2329: functions are called indirectly (`step`), or unused by one of the scripts.
      excludeShellChecks = [
        "SC2016"
        "SC2329"
      ];
    };
  presets = mkScript "mediarr-presets" ./mediarr-presets.sh;
  publicIndexers = mkScript "prowlarr-indexers" ./prowlarr-indexers.sh;
  appUnits = map (a: "${a}.service") [
    "sonarr"
    "radarr"
    "lidarr"
    "prowlarr"
    "flaresolverr"
    "seerr"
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
    # Library folders, qBittorrent, FlareSolverr, Prowlarr's app sync and Seerr's Radarr/Sonarr.
    # Adds only what's missing; re-runs on every boot and whenever the presets change.
    mediarr-presets = {
      description = "Preset Sonarr/Radarr/Lidarr/Prowlarr/Seerr: library folders, qBittorrent, FlareSolverr, indexer sync, request servers";
      wants = appUnits;
      # jellyfin-presets: Seerr signs in with the Jellyfin admin it creates, and finds its libraries
      after =
        appUnits
        ++ lib.optional downloader.qBittorrent.enable "qbittorrent.service"
        ++ lib.optional config.services.jellyfin.enable "jellyfin-presets.service";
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
    #
    # Every public en-US torrent indexer Prowlarr knows (minus XXX-only), tagged for FlareSolverr.
    # Each is added once, so ones deleted in Prowlarr stay deleted.
    prowlarr-indexers = lib.mkIf settings.apps.trackersPublicIndexers {
      description = "Add Prowlarr's public en-US torrent indexers, behind FlareSolverr";
      wants = [
        "prowlarr.service"
        "flaresolverr.service"
      ];
      # After the presets: they set up the FlareSolverr proxy and the apps the indexers sync to
      after = [
        "prowlarr.service"
        "flaresolverr.service"
        "mediarr-presets.service"
      ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${lib.getExe publicIndexers} ${presetsConfig}";
        StateDirectory = "prowlarr-indexers"; # definitions already added
        TimeoutStartSec = "1h"; # each indexer is tested as it is added, several minutes on the first run
        Restart = "on-failure";
        RestartSec = "5min";
      };
    };
  };
  environment.systemPackages = pathpkgs;
  #
  # Library folders (the media path itself comes from storage.nix)
  # (jellyfin.nix creates the same ones, identically)
  systemd.tmpfiles.settings."10-media-libraries" = lib.mapAttrs' (
    _: p:
    lib.nameValuePair p {
      d = {
        mode = "2775";
        inherit user;
        group = "media";
      };
    }
  ) folders;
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
