#
# Schema for options used in `settings.nix`
#
{ lib, ... }:
with lib;
let
  mkSubmod =
    mod:
    types.submodule {
      options = mod;
    };
  #
  # Absolute path, no whitespace (not "/" itself)
  absPath = types.strMatching "/[^[:space:]]+";
  #
  # Filesystems a storage device may use. The installer only *creates* btrfs, xfs and zfs;
  # the rest are for adopting disks that already hold data (e.g. an NTFS drive from a Windows PC).
  fsTypes = [
    "btrfs"
    "xfs"
    "ext4"
    "zfs"
    "ntfs"
    "exfat"
  ];
  #
  # Optional dedicated device for a storage path; null = a plain folder on whatever disk holds the path
  mkDevice =
    what:
    mkOption {
      description = ''
        Dedicated device for ${what}. Leave null to keep it as a plain folder on
        whichever filesystem already holds the path (e.g. the root disk, or the media disk
        when the path is under the media path).
      '';
      default = null;
      type = types.nullOr (mkSubmod {
        fsType = mkOption {
          description = ''
            Filesystem on the device. [${concatStringsSep "|" fsTypes}]
            ntfs and exfat have no Linux ownership/permissions: they are mounted as the built-in
            user and the `media` group, and are best used to bring existing data over.
          '';
          type = types.enum fsTypes;
        };
        source = mkOption {
          description = ''
            What to mount. A stable device path, e.g. "/dev/disk/by-label/media" or
            "/dev/disk/by-uuid/...". For zfs a pool or dataset, e.g. "tank" or "tank/media"
            (mounted by the config, so the dataset should use mountpoint=legacy).
          '';
          type = types.str;
          example = "/dev/disk/by-label/media";
        };
      });
    };
in
{
  options.snowcone = {
    # OS config
    system = mkOption {
      description = "OS configurations";
      type = mkSubmod {
        hostName = mkOption {
          type = types.str;
          default = "snowcone";
          description = "Hostname of snowcone server";
        };
        userName = mkOption {
          type = types.str;
          default = "user";
          description = "Builtin user for the snowcone server";
        };
        userPwd = mkOption {
          type = types.str;
          default = "snowcone";
          description = "Password for builtin user";
        };
        ssh = mkOption {
          description = "SSH login for the built-in user (root can never log in over SSH)";
          default = { };
          type = mkSubmod {
            enable = mkOption {
              type = types.bool;
              default = true;
              description = "Run an SSH server on port 22.";
            };
            authorizedKeys = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "ssh-ed25519 AAAA... you@laptop" ];
              description = ''
                Public keys that can log in as the built-in user. Once any are set,
                password login over SSH is turned off.
              '';
            };
          };
        };
        splash = mkOption {
          description = "Login splash screen (logo, CPU/RAM/disk usage, update commands)";
          default = { };
          type = mkSubmod {
            enable = mkOption {
              type = types.bool;
              default = true;
              description = ''
                Show the splash on interactive logins (console and SSH). Each user can also
                hide it for themselves with `touch ~/.hushlogin`. Run `snowcone-splash` to see it any time.
              '';
            };
          };
        };
        gpu = mkOption {
          type = types.enum [
            "nvidia"
            "amd"
            "intel"
            "none"
          ];
          default = "none";
          description = "GPU used by the server. [nvidia|amd|intel|none]";
        };
        timeZone = mkOption {
          type = types.str;
          default = "America/Los_Angeles";
          description = "Localized timezone";
        };
        autoUpgrade = mkOption {
          description = "Enables automatic upgrades & reboots";
          type = mkSubmod {
            enable = mkEnableOption "Use of auto upgrade";
            repo = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "github:you/snowcone-fleet#living-room";
              description = ''
                Flake (FLAKEREF#host) that holds this machine's configuration. Used by auto-upgrade
                (required when it is enabled) and by `nixos-refresh` / `nixos-stage`. When null,
                those commands use /etc/snowcone/flake, which the installer writes.
              '';
            };
            autoReboot = mkOption {
              type = types.bool;
              default = false;
              description = "enables automatic reboots to move into upgraded builds";
            };
          };
        };
        #
        # Required by ZFS. The installer generates one when it creates a pool.
        hostId = mkOption {
          description = "networking.hostId: 8 hex characters, unique per machine. Required when any storage uses zfs.";
          type = types.nullOr (types.strMatching "[0-9a-f]{8}");
          default = null;
          example = "8425e349";
        };
        #
        # Where media and downloads live. Usually written by the installer.
        storage = mkOption {
          description = "Media and download storage";
          default = { };
          type = mkSubmod {
            # NAS data - downloaded media, DVD/Blu-ray backups
            media = mkOption {
              description = "Media library storage";
              default = { };
              type = mkSubmod {
                path = mkOption {
                  description = "Where the media library lives";
                  type = absPath;
                  default = "/nas";
                };
                device = mkDevice "the media library";
              };
            };
            # Download / torrent cache
            downloads = mkOption {
              description = "Download (torrent) cache storage";
              default = { };
              type = mkSubmod {
                path = mkOption {
                  description = ''
                    Where in-progress downloads live. With no device, a path under the media path
                    shares the media disk; xfs on its own disk avoids copy-on-write overhead.
                  '';
                  type = absPath;
                  default = "/nas/downloads";
                };
                device = mkDevice "the download cache";
              };
            };
          };
        };
      };
    };
    # App config
    apps = mkOption {
      description = "App configurations";
      type = mkSubmod {
        mediaApp = mkOption {
          type = types.enum [
            "plex"
            "jellyfin"
            "both"
            "none"
          ];
          default = "both";
          description = ''
            Media server to be used on the snowcone server. Jellyfin (and Seerr with it) is set
            up automatically. Plex, and Seerr with Plex, need manual setup in the browser: both
            sign in through plex.tv, so there's no local account to provision.
          '';
        };
        jellyfinPassword = mkOption {
          description = ''
            Password for Jellyfin's admin account (the username is `userName`), set by its
            first-run setup. Also signs Seerr in to Jellyfin when the trackers are on. Only used
            while Jellyfin has no admin yet, so changing it in Jellyfin sticks.
            Stored in plain text in the Nix store: change it in Jellyfin after the first login.
          '';
          type = types.str;
          default = "snowcone";
        };
        trackers = mkEnableOption "Sonarr/Radarr/Lidarr/Prowlarr/Seerr";
        trackersPassword = mkOption {
          description = ''
            First login for Sonarr, Radarr, Lidarr and Prowlarr; the username is `userName`.
            Only set while an app has no login yet, so changing it in the app's UI sticks.
            Stored in plain text in the Nix store: change it in each app after the first login.
          '';
          type = types.str;
          default = "snowcone";
        };
        trackersPublicIndexers = mkOption {
          description = ''
            Add every public en-US torrent indexer Prowlarr has (except XXX-only ones), tagged
            "flaresolverr" so FlareSolverr handles Cloudflare challenges. Each is added once:
            indexers deleted in Prowlarr stay deleted. Needs `trackers`.
          '';
          type = types.bool;
          default = true;
        };
        downloader = mkOption {
          description = "qBittorent & Wireguard config";
          type = mkSubmod {
            qBittorrent = mkOption {
              description = "qBittorrent configurations";
              type = mkSubmod {
                enable = mkEnableOption "qBittorrent";
                webUIPassword_PBKDF2 = mkOption {
                  description = "Password for the webUI. Username is the same as login. Uses PBKDF2 formated hash. Defaults to 'snowcone'.";
                  type = types.str;
                  default = "iRMneB+acEDOgM6wkT8S0w==:R+aAwHXg3erqPvYKj1hL7RQbb7v6qCz47quFqJNKAbNyQvg9WZVOi7TBMelONTCmFV3L+LPsC/0IU7g++TS4mw==";
                };
                webUIPassword = mkOption {
                  description = ''
                    The same password in plain text, for Sonarr/Radarr/Lidarr/Prowlarr to log in to
                    qBittorrent (set once, when the trackers are first set up). Keep it in sync with
                    webUIPassword_PBKDF2. Stored in plain text in the Nix store.
                  '';
                  type = types.str;
                  default = "snowcone";
                };
                authBypassSubnets = mkOption {
                  description = ''
                    Subnets that can use the WebUI without logging in, e.g. [ "192.168.1.0/24" ].
                    Empty (the default) means everyone has to log in.
                  '';
                  type = types.listOf types.str;
                  default = [ ];
                };
                torrentingPort = mkOption {
                  description = "Port that will be used for torrenting. Not WebUI.";
                  type = types.int;
                  default = 57386;
                };
                activeDownloads = mkOption {
                  description = "How many torrents can download at once. Defaults to 4. Set as -1 to remove the limit.";
                  type = types.int;
                  default = 4;
                };
                seedRatio = mkOption {
                  description = "Global seed ratio for torrents. Only cowards use < 2. Defaults to 2.";
                  type = types.int;
                  default = 2;
                };
              };
            };
            wireGuard = mkOption {
              description = ''
                WireGuard VPN for qBittorrent, split tunnel. qBittorrent runs in its own
                network namespace whose only route out is the tunnel. Nothing else on the
                machine uses the VPN, and qBittorrent has no internet if the tunnel is down.
              '';
              type = mkSubmod {
                enable = mkEnableOption "the WireGuard VPN for qBittorrent";
                configFile = mkOption {
                  description = ''
                    agenix-encrypted wg-quick .conf from your VPN provider, e.g.
                    `./secrets/wg0.conf.age`. Must contain Address, DNS and a [Peer].
                    AllowedIPs only applies inside the namespace; PostUp, Table etc. are ignored.
                    Never point this at a plain .conf: it would be copied into the Nix store.
                  '';
                  type = types.nullOr types.path;
                  default = null;
                };
                allowedIngress = mkOption {
                  description = "Subnets allowed to reach the qBittorrent WebUI (port 8080 on this machine). Defaults to the private ranges.";
                  type = types.listOf types.str;
                  default = [
                    "10.0.0.0/8"
                    "172.16.0.0/12"
                    "192.168.0.0/16"
                  ];
                };
              };
            };
          };
        };
        docker = mkOption {
          description = "Docker daemon + CLI. The built-in user is added to the docker group.";
          default = { };
          type = mkSubmod {
            enable = mkEnableOption "docker";
            autoPrune = mkOption {
              description = "Scheduled `docker system prune`: stopped containers, unused networks, untagged images and dangling build cache. Volumes and tagged images are kept.";
              default = { };
              type = mkSubmod {
                enable = mkOption {
                  type = types.bool;
                  default = true;
                  description = "Prune unused Docker resources on a schedule.";
                };
                dates = mkOption {
                  type = types.str;
                  default = "weekly";
                  description = "When to prune, in systemd calendar format.";
                };
              };
            };
            registryMirrors = mkOption {
              description = ''
                Pull-through mirrors for Docker Hub, tried in order before docker.io.
                Docker only mirrors Docker Hub: images from other registries are pulled from
                that registry directly, and unqualified names (`nginx`) always mean Docker Hub.
              '';
              type = types.listOf types.str;
              default = [ ];
              example = [ "https://mirror.gcr.io" ];
            };
            insecureRegistries = mkOption {
              description = "Registries (host:port) Docker may reach over plain HTTP or with self-signed TLS, e.g. a LAN mirror.";
              type = types.listOf types.str;
              default = [ ];
              example = [ "192.168.1.10:5000" ];
            };
          };
        };
        nfs = mkOption {
          description = "NFSv4 server (TCP 2049)";
          default = { };
          type = mkSubmod {
            enable = mkEnableOption "nfs";
            shares = mkOption {
              description = "Folders to export over NFS. Missing folders are created at startup.";
              default = [ ];
              example = [
                {
                  path = "/nas/media";
                  allowed = [ "192.168.1.0/24" ];
                  access = "ro";
                }
              ];
              type = types.listOf (mkSubmod {
                path = mkOption {
                  description = "Folder to share";
                  type = absPath;
                };
                allowed = mkOption {
                  description = "Clients allowed to mount: IPs, CIDRs or hostnames. Defaults to the private ranges.";
                  type = types.nonEmptyListOf (types.strMatching "[^[:space:]()]+");
                  default = [
                    "10.0.0.0/8"
                    "172.16.0.0/12"
                    "192.168.0.0/16"
                  ];
                };
                access = mkOption {
                  description = "Read-write or read-only. [rw|ro]";
                  type = types.enum [
                    "rw"
                    "ro"
                  ];
                  default = "ro";
                };
              });
            };
          };
        };
        smb = mkOption {
          description = ''
            SMB (Windows file sharing) server, visible under Network in Windows Explorer.
            Log in as the built-in user; the SMB password starts as userPwd (change it with `smbpasswd`).
          '';
          default = { };
          type = mkSubmod {
            enable = mkEnableOption "smb";
            shares = mkOption {
              description = "Folders to share. Missing folders are created at startup.";
              default = [ ];
              example = [
                {
                  name = "Media";
                  path = "/nas/media";
                  access = "ro";
                  guest = true;
                }
              ];
              type = types.listOf (mkSubmod {
                name = mkOption {
                  description = ''Share name, as seen from Windows (\\snowcone\<name>)'';
                  type = types.strMatching "[A-Za-z0-9_.-]+";
                };
                path = mkOption {
                  description = "Folder to share";
                  type = absPath;
                };
                access = mkOption {
                  description = "Whether the built-in user can write, or only read. [rw|ro]";
                  type = types.enum [
                    "rw"
                    "ro"
                  ];
                  default = "ro";
                };
                guest = mkOption {
                  description = ''
                    Let anyone on an allowed network read the share without logging in.
                    Guests can never write. Recent Windows versions block guest access by default.
                  '';
                  type = types.bool;
                  default = false;
                };
                allowed = mkOption {
                  description = "Clients allowed to connect: IPs, CIDRs or hostnames. Defaults to the private ranges.";
                  type = types.nonEmptyListOf (types.strMatching "[^[:space:],]+");
                  default = [
                    "10.0.0.0/8"
                    "172.16.0.0/12"
                    "192.168.0.0/16"
                  ];
                };
              });
            };
          };
        };
        adguard = mkOption {
          description = ''
            AdGuard Home: network-wide ad and tracker blocking DNS server (port 53).
            Point your router's DHCP DNS setting at this machine to cover every device.
          '';
          default = { };
          type = mkSubmod {
            enable = mkEnableOption "AdGuard Home";
            webPort = mkOption {
              description = "Port for the web UI.";
              type = types.port;
              default = 3000;
            };
            passwordHash = mkOption {
              description = ''
                bcrypt hash of the web UI password; the username is the built-in user.
                Make one with `mkpasswd -m bcrypt` or `htpasswd -nbB user <password>`. Defaults to 'snowcone'.
              '';
              type = types.strMatching "\\$2[aby]?\\$.+";
              default = "$2b$10$kyLODeljxjl9u8dzFsoYj.SJWHi7iWWd4zzydv6ub5eSwqDRVZOsq";
            };
            upstreams = mkOption {
              description = ''
                Where allowed queries are forwarded. Plain IPs, DNS-over-HTTPS (https://...)
                or DNS-over-TLS (tls://...). Defaults to Quad9 and Cloudflare over HTTPS.
              '';
              type = types.nonEmptyListOf types.str;
              default = [
                "https://dns.quad9.net/dns-query"
                "https://cloudflare-dns.com/dns-query"
              ];
            };
          };
        };
        nginx = mkOption {
          description = ''
            Reverse proxy: every enabled app gets <name>.<domainName> (sonarr, radarr, qbit, jellyfin, ...).
            Sites are LAN-only unless listed in externalEndpoints; anything else from outside the
            private ranges has its connection closed with no response.
          '';
          default = { };
          type = mkSubmod {
            enable = mkEnableOption "Nginx";
            domainName = mkOption {
              description = ''
                Domain the sites live under, e.g. "home.example.com" gives sonarr.home.example.com.
                Point *.<domainName> (and <domainName>) at this machine in your DNS.
              '';
              type = types.nullOr (types.strMatching "[a-z0-9.-]+\\.[a-z0-9-]+");
              default = null;
              example = "home.example.com";
            };
            homepage = mkOption {
              description = ''
                Serve a page linking to every site when nginx is reached by IP, by <domainName>,
                or by a name it doesn't know. Off: those requests are dropped.
              '';
              type = types.bool;
              default = true;
            };
            sites = mkOption {
              description = ''
                Extra sites, as name = upstream URL. Each becomes <name>.<domainName>.
                Reusing a built-in name (e.g. "jellyfin") replaces that site.
              '';
              type = types.attrsOf types.str;
              default = { };
              example = {
                homeassistant = "http://127.0.0.1:8123";
              };
            };
            externalEndpoints = mkOption {
              description = ''
                Sites (full names) that may be reached from outside the private ranges,
                e.g. [ "jellyfin.home.example.com" ]. Only list apps that have their own login.
              '';
              type = types.listOf types.str;
              default = [ ];
              example = [ "jellyfin.home.example.com" ];
            };
            hardening = mkOption {
              description = ''
                Extra protection for externalEndpoints (LAN-only sites are left alone): login rate
                limits, security headers, scanner paths dropped, and fail2ban bans for clients that
                keep probing.
              '';
              default = { };
              type = mkSubmod {
                enable = mkOption {
                  description = "Harden the externalEndpoints sites.";
                  type = types.bool;
                  default = true;
                };
                loginRate = mkOption {
                  description = ''
                    Login attempts allowed per client IP, as an nginx rate ("10r/m" = 10 a minute),
                    on the built-in apps' login URLs. A burst of 5 more is allowed; past that: HTTP 429.
                  '';
                  type = types.strMatching "[0-9]+r/[sm]";
                  default = "10r/m";
                };
                fail2ban = mkOption {
                  description = ''
                    Ban (at the firewall, every port) internet clients that hit dropped URLs or the
                    login rate limit 3 times in 10 minutes. 1 hour, doubling for repeat offenders.
                    Private ranges are never banned. Also turns on fail2ban's SSH jail.
                  '';
                  type = types.bool;
                  default = true;
                };
              };
            };
            acme = mkOption {
              description = ''
                Let's Encrypt certificates (bring-your-own certs are not supported).
                With dnsProvider set, one wildcard cert covers every site and everything is HTTPS.
                Without it, only externalEndpoints get certs (HTTP-01: ports 80 and 443 must be
                forwarded to this machine) and LAN-only sites are plain HTTP.
              '';
              default = { };
              type = mkSubmod {
                email = mkOption {
                  description = "Contact address for Let's Encrypt (optional).";
                  type = types.nullOr types.str;
                  default = null;
                };
                dnsProvider = mkOption {
                  description = ''
                    lego DNS provider name for DNS-01, e.g. "cloudflare", "porkbun", "route53".
                    List: https://go-acme.github.io/lego/dns/
                  '';
                  type = types.nullOr types.str;
                  default = null;
                  example = "cloudflare";
                };
                credentialsFile = mkOption {
                  description = ''
                    agenix-encrypted env file with the provider's API credentials, e.g.
                    `./secrets/acme-dns.age` containing CF_DNS_API_TOKEN=... for cloudflare.
                    Required with dnsProvider.
                  '';
                  type = types.nullOr types.path;
                  default = null;
                };
              };
            };
          };
        };
        #
        #  WIP! below here
        #
        sandbox = mkOption {
          description = "sandbox vm config";
          type = mkSubmod {
            enable = mkEnableOption "sandbox vm";
          };
        };
      };
    };
    #
  };
}
