#
# uses port [8096]
{
  appDataDir ? "/var/lib",
}:
{ user, ... }:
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
}
