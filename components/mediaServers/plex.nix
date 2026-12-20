/*
  Plex Media Server + Tautulli
  Inbound port [32400,8181]
*/
{ settings, ... }:
let
  user = settings.system.userName;
  appDataDir = "/var/lib";
in
{
  # ensures group is created
  users.groups.media = { };
  users.users.${user}.extraGroups = [ "media" ];
  #
  services = {
    plex = {
      enable = true;
      openFirewall = true;
      group = "media";
      dataDir = "${appDataDir}/plex";
    };
    tautulli = {
      # Runs under plexpy:nogroup
      enable = true;
      openFirewall = true;
      dataDir = "${appDataDir}/tautulli";
    };
  };
  #
}
