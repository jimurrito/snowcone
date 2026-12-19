/*
  Mediarr Stack [Sonarr,Radarr,Lidarr]
  Inbound port [8989,7878,8686]
*/
{
  appDataDir ? "/var/lib",
  sonarrKeyPath,
}:
{
  config,
  pkgs,
  user,
  ...
}:
let
  pathpkgs = with pkgs; [
    ffmpeg
    bash
  ];
in
{
  #
  # creates group
  users.groups.media = { };
  # Adds builtin user to media group
  users.users.${user}.extraGroups = [ "media" ];
  #
  # Put FFMPEG into the path for sonarr/radarr
  systemd.services = {
    sonarr.path = pathpkgs;
    radarr.path = pathpkgs;
  };
  environment.systemPackages = pathpkgs;
  #
  #
  services = {
    # TV Tracker
    sonarr = {
      enable = true;
      openFirewall = true;
      group = "media";
      dataDir = "${appDataDir}/sonarr";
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
      dataDir = "${appDataDir}/radarr";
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
      dataDir = "${appDataDir}/lidarr";
      settings.server = {
        port = 8686;
        bindaddress = "*";
      };
    };
    # Sonarr cleaner 
    sonarr-cleanup = {
      enable = true;
      interval = "hourly";
      keyPath = config.age.secrets.sonarr-key.path;
    };
  };
  #
  # Sonarr API key
  age.secrets.sonarr-key = {
    file = sonarrKeyPath;
    owner = "sonarr-cleanup";
    group = "sonarr-cleanup";
    mode = "0440"; # rr-
  };
  #
}
