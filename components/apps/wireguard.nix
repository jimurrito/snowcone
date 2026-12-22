/*
  WireGuard for qBittorrent, split tunnel (VPN-Confinement).

  Only qBittorrent is put in the `snowvpn` network namespace. Its sole route out is the
  tunnel, so:
   - the host's routing is untouched: Plex/Jellyfin/upgrades/SSH never use the VPN
   - the provider .conf's AllowedIPs = 0.0.0.0/0 only applies inside the namespace
   - if the tunnel is down, qBittorrent has no internet (kill switch)

  The WebUI is reachable at <host>:8080 through a port mapping into the namespace.

  Changing the .conf: `nixos-rebuild` won't apply it. Run
    systemctl restart snowvpn-tunnel   # new peer/endpoint/key
    systemctl reload snowvpn           # new Address/DNS
*/
{ config, settings, ... }:
let
  wgCfg = settings.apps.downloader.wireGuard;
  qbitCfg = settings.apps.downloader.qBittorrent;
  ns = "snowvpn"; # VPN-Confinement limits namespace names to 7 characters
  webuiPort = config.services.qbittorrent.webuiPort;
in
{
  assertions = [
    {
      assertion = qbitCfg.enable;
      message = "snowcone: apps.downloader.wireGuard only carries qBittorrent traffic; enable apps.downloader.qBittorrent too.";
    }
    {
      assertion = wgCfg.configFile != null;
      message = "snowcone: apps.downloader.wireGuard.enable needs configFile, an agenix-encrypted wg-quick .conf (e.g. ./secrets/wg0.conf.age).";
    }
  ];
  #
  # Decrypted to /run/agenix at activation, before the namespace service reads it
  age.secrets.wireguard-conf = {
    file = wgCfg.configFile;
    owner = "root";
    group = "root";
    mode = "0400";
  };
  #
  vpnNamespaces.${ns} = {
    enable = true;
    wireguardConfigFile = config.age.secrets.wireguard-conf.path;
    # Host <-> namespace link. APIPA (link-local) so it can't clash with a LAN subnet;
    # 169.254.169.0/24 is avoided since cloud metadata services live at 169.254.169.254.
    bridgeAddress = "169.254.251.1";
    namespaceAddress = "169.254.251.2";
    inherit (wgCfg) allowedIngress;
    # host:8080 -> namespace:8080 (WebUI)
    portMappings = [
      {
        from = webuiPort;
        to = webuiPort;
      }
    ];
    # Incoming peers over the tunnel; only useful if the provider forwards this port
    vpn.allowedTCPPorts = [ qbitCfg.torrentingPort ];
    vpn.allowedUDPPorts = [ qbitCfg.torrentingPort ];
  };
  #
  systemd.services.qbittorrent.vpnConfinement = {
    enable = true;
    vpnNamespace = ns;
  };
}
