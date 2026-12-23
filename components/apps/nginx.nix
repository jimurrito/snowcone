#
# Reverse proxy for the enabled apps: <name>.<domainName> -> the app's local port.
#
#  - LAN only by default: requests from outside the private ranges get `return 444`
#    (connection closed, no response), except for sites listed in externalEndpoints.
#  - TLS via ACME only. With acme.dnsProvider: one wildcard cert, every site HTTPS.
#    Without: externalEndpoints get HTTP-01 certs, LAN sites stay plain HTTP.
#  - Default server (IP, bare domain, unknown names): the homepage, or dropped.
#
# Ports: TCP 80/443
#
{
  lib,
  pkgs,
  config,
  settings,
  ...
}:
let
  inherit (lib)
    optionalAttrs
    mapAttrs'
    nameValuePair
    attrNames
    elem
    concatMapStrings
    ;
  nginxCfg = settings.apps.nginx;
  acmeCfg = nginxCfg.acme;
  apps = settings.apps;
  # Placeholder when unset, so evaluation reaches the domainName assertion instead of a null error
  domain = if nginxCfg.domainName != null then nginxCfg.domainName else "domain-name-not-set.invalid";
  wildcard = acmeCfg.dnsProvider != null;
  #
  local = port: "http://127.0.0.1:${toString port}";
  # With the VPN, qBittorrent lives in a network namespace: reach it on its namespace address
  qbitHost =
    if apps.downloader.wireGuard.enable then
      config.vpnNamespaces.snowvpn.namespaceAddress
    else
      "127.0.0.1";
  #
  # Built-in apps, only when enabled
  builtinSites =
    optionalAttrs apps.trackers {
      sonarr = local 8989;
      radarr = local 7878;
      lidarr = local 8686;
      seerr = local 5055;
      prowlarr = local 9696;
    }
    // optionalAttrs apps.downloader.qBittorrent.enable {
      qbit = "http://${qbitHost}:${toString config.services.qbittorrent.webuiPort}";
    }
    // optionalAttrs (elem apps.mediaApp [ "plex" "both" ]) {
      plex = local 32400;
      tautulli = local 8181;
    }
    // optionalAttrs (elem apps.mediaApp [ "jellyfin" "both" ]) {
      jellyfin = local 8096;
    }
    // optionalAttrs apps.adguard.enable {
      adguard = local apps.adguard.webPort;
    };
  sites = builtinSites // nginxCfg.sites;
  fqdn = name: "${name}.${domain}";
  isExternal = name: elem (fqdn name) nginxCfg.externalEndpoints;
  hasTLS = name: wildcard || isExternal name;
  #
  # Drop (no response) anything from outside the LAN
  lanOnly = ''
    if ($snowcone_lan = 0) { return 444; }
  '';
  #
  mkSite =
    name: upstream:
    nameValuePair (fqdn name) (
      {
        locations."/" = {
          proxyPass = upstream;
          proxyWebsockets = true;
        };
        extraConfig = lib.optionalString (!isExternal name) lanOnly;
      }
      // optionalAttrs wildcard {
        forceSSL = true;
        useACMEHost = domain;
      }
      // optionalAttrs (!wildcard && isExternal name) {
        forceSSL = true;
        enableACME = true;
      }
    );
  #
  homepage = pkgs.writeTextDir "index.html" ''
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>${settings.system.hostName}</title>
      <style>
        :root { color-scheme: light dark; --bg: #f4f6f8; --card: #fff; --fg: #1d2330; --muted: #6b7280; --accent: #2f7de1; }
        @media (prefers-color-scheme: dark) { :root { --bg: #12151b; --card: #1c212b; --fg: #e6e9ef; --muted: #8b93a3; --accent: #6aa8ff; } }
        body { margin: 0; font: 16px/1.5 system-ui, sans-serif; background: var(--bg); color: var(--fg); }
        main { max-width: 760px; margin: 0 auto; padding: 48px 20px; }
        h1 { margin: 0 0 4px; font-size: 28px; }
        p { margin: 0 0 28px; color: var(--muted); }
        ul { list-style: none; padding: 0; margin: 0; display: grid; grid-template-columns: repeat(auto-fill, minmax(200px, 1fr)); gap: 12px; }
        a { display: block; padding: 14px 16px; border-radius: 10px; background: var(--card); color: var(--fg); text-decoration: none; box-shadow: 0 1px 2px rgb(0 0 0 / .08); }
        a:hover { outline: 2px solid var(--accent); }
        a span { display: block; color: var(--muted); font-size: 13px; overflow-wrap: anywhere; }
      </style>
    </head>
    <body>
      <main>
        <h1>${settings.system.hostName}</h1>
        <p>Sites on ${domain}</p>
        <ul>
    ${concatMapStrings (
      name:
      let
        url = "${if hasTLS name then "https" else "http"}://${fqdn name}";
      in
      ''
        <li><a href="${url}">${name}<span>${fqdn name}</span></a></li>
      ''
    ) (attrNames sites)}
        </ul>
      </main>
    </body>
    </html>
  '';
  #
  defaultSite = {
    default = true;
    serverName = "_";
    serverAliases = [ domain ];
    extraConfig = lanOnly;
    locations."/" =
      if nginxCfg.homepage then
        {
          root = homepage;
          tryFiles = "/index.html =404";
        }
      else
        { return = "444"; };
  }
  // (
    if wildcard then
      {
        addSSL = true;
        useACMEHost = domain;
      }
    else
      { rejectSSL = true; }
  );
in
{
  assertions = [
    {
      assertion = nginxCfg.domainName != null;
      message = "snowcone: apps.nginx.enable needs apps.nginx.domainName, e.g. \"home.example.com\".";
    }
    {
      assertion = wildcard -> acmeCfg.credentialsFile != null;
      message = "snowcone: apps.nginx.acme.dnsProvider needs acme.credentialsFile, an agenix-encrypted env file with the provider's API credentials.";
    }
  ]
  ++ lib.optionals (nginxCfg.domainName != null) (map (ep: {
    assertion = elem ep (map fqdn (attrNames sites));
    message = "snowcone: apps.nginx.externalEndpoints has \"${ep}\", which is not one of the sites: ${
      lib.concatStringsSep ", " (map fqdn (attrNames sites))
    }.";
  }) nginxCfg.externalEndpoints);
  #
  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;
    recommendedGzipSettings = true;
    recommendedOptimisation = true;
    clientMaxBodySize = "100m";
    # 1 = private/loopback address, used by `lanOnly`
    appendHttpConfig = ''
      geo $snowcone_lan {
        default 0;
        127.0.0.0/8 1;
        10.0.0.0/8 1;
        172.16.0.0/12 1;
        192.168.0.0/16 1;
        169.254.0.0/16 1;
        ::1 1;
        fc00::/7 1;
        fe80::/10 1;
      }
    '';
    virtualHosts = {
      "_default" = defaultSite;
    }
    // mapAttrs' mkSite sites;
  };
  #
  networking.firewall.allowedTCPPorts = [
    80
    443
  ];
  #
  # ACME (Let's Encrypt)
  security.acme = {
    acceptTerms = true;
    defaults.email = acmeCfg.email;
    certs = optionalAttrs (wildcard && acmeCfg.credentialsFile != null) {
      ${domain} = {
        extraDomainNames = [ "*.${domain}" ];
        dnsProvider = acmeCfg.dnsProvider;
        environmentFile = config.age.secrets.acme-dns.path;
        group = config.services.nginx.group;
      };
    };
  };
  age.secrets = optionalAttrs (wildcard && acmeCfg.credentialsFile != null) {
    acme-dns = {
      file = acmeCfg.credentialsFile;
      owner = "acme";
      group = "acme";
      mode = "0400";
    };
  };
}
