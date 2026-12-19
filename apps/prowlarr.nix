# Seperate from the mediarr.nix as this service should be used behind a VPN
#           [Prowlarr,Flaresolver]
# Uses port [9696, 8191]
{
  appDataDir ? "/var/lib",
}:
{ ... }:
{
  services.prowlarr = {
    enable = true;
    openFirewall = true;
    dataDir = "${appDataDir}/prowlarr";
    settings.server = {
      port = 9696;
      bindaddress = "*";
    };
  };
  #
  services.flaresolverr = {
    enable = true;
    openFirewall = true;
    port = 8191;
  };
}
