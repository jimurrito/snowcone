#
# AdGuard Home: network-wide ad/tracker blocking DNS.
#
# DNS on port 53 (TCP+UDP), web UI on `apps.adguard.webPort` (default 3000).
# To cover the whole network, set this machine as the DNS server in your router's DHCP settings.
#
# The values set here (login, upstreams, ports) are re-applied on every start; everything else
# (blocklists, custom rules, clients, query log settings) is managed in the web UI and kept.
#
{ settings, ... }:
let
  adguardCfg = settings.apps.adguard;
  user = settings.system.userName;
in
{
  services.adguardhome = {
    enable = true;
    mutableSettings = true;
    openFirewall = true; # web UI port
    settings = {
      http.address = "0.0.0.0:${toString adguardCfg.webPort}";
      users = [
        {
          name = user;
          password = adguardCfg.passwordHash;
        }
      ];
      dns = {
        bind_hosts = [ "0.0.0.0" ];
        port = 53;
        upstream_dns = adguardCfg.upstreams;
        # Plain DNS used only to look up the upstream hostnames (DoH/DoT)
        bootstrap_dns = [
          "9.9.9.9"
          "1.1.1.1"
        ];
      };
    };
  };
  #
  networking.firewall = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [ 53 ];
  };
}
