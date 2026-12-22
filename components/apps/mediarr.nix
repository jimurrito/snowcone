/*
  Mediarr Stack | Sonarr | Radarr | Lidarr | Seerr | Prowlarr | Flaresolverr |
  Inbound port  |  8989  |  7878  |  8686  |  5055 |   9696   |     8191     |
*/
{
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
