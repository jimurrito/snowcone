#
# uses port [8096]
{
  lib,
  pkgs,
  settings,
  ...
}:
let
  user = settings.system.userName;
  appDataDir = "/var/lib";
  port = 8096; # Jellyfin's default; set in its own network settings, not here
  folders = import ../libraryFolders.nix settings.system.storage.media.path;
  #
  # What jellyfin-presets.sh sets up (see that file)
  presetsConfig = pkgs.writeText "jellyfin-presets.json" (
    builtins.toJSON {
      url = "http://127.0.0.1:${toString port}";
      serverName = settings.system.hostName;
      username = user;
      password = settings.apps.jellyfinPassword;
      libraries = [
        {
          name = "Movies";
          type = "movies";
          path = folders.movies;
        }
        {
          name = "Shows";
          type = "tvshows";
          path = folders.tv;
        }
        {
          name = "Music";
          type = "music";
          path = folders.music;
        }
      ];
    }
  );
  presets = pkgs.writeShellApplication {
    name = "jellyfin-presets";
    runtimeInputs = with pkgs; [
      curl
      jq
      coreutils
    ];
    text = builtins.readFile ./jellyfin-presets.sh;
    excludeShellChecks = [ "SC2016" ]; # $vars in single quotes are jq's
  };
in
{
  # ensures group is created
  users.groups.media = { };
  users.users.${user}.extraGroups = [ "media" ];
  #
  services.jellyfin = {
    enable = true;
    openFirewall = true;
    group = "media";
    dataDir = "${appDataDir}/jellyfin";
    cacheDir = "${appDataDir}/jellyfin/cache";
  };
  #
  # Library folders (the media path itself comes from storage.nix; mediarr.nix creates the
  # same ones, identically)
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
  # First-run wizard (admin account) and Movies/Shows/Music libraries, through Jellyfin's API.
  # Adds only what's missing; re-runs on every boot and whenever the presets change.
  systemd.services.jellyfin-presets = {
    description = "Preset Jellyfin: first-run setup, admin account, libraries";
    wants = [ "jellyfin.service" ];
    after = [ "jellyfin.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe presets} ${presetsConfig}";
      TimeoutStartSec = "10min";
      Restart = "on-failure";
      RestartSec = "1min";
    };
  };
}
