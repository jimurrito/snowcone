<p align="center">
  <img src="assets/banner.svg" alt="snowcone" width="100%">
</p>

# snowcone

NixOS config for low-maintenance home media servers. All the logic lives in this repo; each machine just has a small `settings.nix`:

```nix
{
  system = {
    hostName = "living-room";
    gpu = "intel";
    timeZone = "America/Chicago";
  };
  apps.mediaApp = "jellyfin";
}
```

Snowcone turns that into a full system: GPU drivers (via [nixos-hardware](https://github.com/NixOS/nixos-hardware)), Plex and/or Jellyfin, storage mounts, SSH, and optional daily auto-upgrades from the machine's own flake. It can also run the *arr stack and qBittorrent (with qBittorrent alone behind a WireGuard VPN), an nginx reverse proxy that gives every app its own name with Let's Encrypt certificates, AdGuard Home, SMB and NFS shares, and Docker. Settings are checked against a schema ([`builders/options.nix`](builders/options.nix)), so a typo fails the build instead of quietly doing the wrong thing. Secrets are handled by [agenix](https://github.com/ryantm/agenix).

Still a work in progress. Targets NixOS 26.11 on x86_64; aarch64 is experimental.

Website, with a step-by-step setup guide and FAQ: <https://jimurrito.github.io/snowcone/>. Installer ISOs are on the [releases page](https://github.com/jimurrito/snowcone/releases/latest).

## Setting up a machine

### From the live CD

Download the ISO from the [latest release](https://github.com/jimurrito/snowcone/releases/latest), write it to a USB stick, and boot it on the target machine. It has to boot in UEFI mode. Each release has the ISO as a `.zip` (Windows: Extract All, then write it with Rufus in DD image mode or balenaEtcher) and as a `.tar.gz` (Linux/macOS: `tar -xzf`, then `dd`), plus `SHA256SUMS`. New ISOs are built on Jan 1 and Jul 1. The ISO is only the installer: the system it installs comes from your repo, so an older ISO still installs whatever snowcone version your `flake.lock` pins.

Or build it yourself:

```sh
nix build .#nixosConfigurations.livecd.config.system.build.isoImage
```

If the installer can't get online, it offers `nmtui` to set up Wi-Fi or a static IP. For a private config repo, choose "Add a GitHub access token" when the fetch fails; the token is used for that install only and never saved.

The installer starts on tty1 (run `snowcone-install` to restart it). It asks for your `repo#host`, shows that host's settings, then has you pick disks:

- The **system disk** gets wiped and partitioned with the labels the config expects (`boot`, `swap`, `nixos`).
- **Data disks** can be btrfs or xfs (single disk), btrfs raid1, a ZFS mirror or raidz1/raidz2, or an existing disk kept as-is (NTFS and exFAT work too).

If the config uses agenix, the installer can create the machine's SSH key pair, which goes wherever `age.identityPaths` points (`/home/<user>/.ssh/<hostName>` for snowcone). It shows the public key, as text and as a QR code on the console. Add it to that host's recipients in `secrets.nix`, run `agenix -r`, and push. The installer then fetches the repo again, re-evaluates the system, and test-decrypts every secret with the new key. If something doesn't decrypt yet, choose "Check again" until it does. The private key stays on the machine and lives in RAM until the install, so it survives restarting the installer but not a reboot.

Nothing gets written until you type `ERASE` on the summary screen. `snowcone-install --dry-run` walks through everything without touching disks.

Each new data disk gets a role. The media library and download cache come out as `settings.nix` lines (`system.storage.*`); anything else (backups, extra space) comes out as a `hardware.nix` snippet. Both are printed at the end and saved to `/etc/snowcone/` on the new system. Paste them into your repo and push, or the disks won't be mounted after the next upgrade.

You can also run the install over SSH: `ssh root@<ip>`, password `snowcone`. The welcome screen shows the address. Anyone on the same network can log in the same way while the live CD is up, so don't boot it on networks you don't trust.

### By hand

```sh
mkdir snowcone-host && cd snowcone-host
nix flake init -t github:jimurrito/snowcone
```

That gives you:

- `flake.nix`: pulls in snowcone and builds `nixosConfigurations.snowcone`. You shouldn't need to touch it.
- `settings.nix`: this machine's settings.
- `hardware.nix`: disks and kernel modules. Leave it empty to use the generic x86_64 module, or paste in `nixos-generate-config --show-hardware-config`.

Then:

```sh
sudo nixos-rebuild boot --flake .#snowcone
```

To upgrade, bump the lock and rebuild:

```sh
nix flake update snowcone
sudo nixos-rebuild boot --flake .#snowcone
```

I'd use `boot` over `switch` on machines other people use, so changes land on the next reboot instead of in the middle of a movie.

On the machine itself, two commands rebuild from the machine's flake (re-fetched each time) using [nh](https://github.com/nix-community/nh). The flake is `autoUpgrade.repo` when set, otherwise the `repo#host` the installer recorded in `/etc/snowcone/flake` (edit that file to point somewhere else):

- `nixos-stage`: build, and boot into it on the next reboot (`nh os boot`)
- `nixos-refresh`: build and switch to it now (`nh os switch`)

Extra arguments go to nh, e.g. `nixos-refresh --ask`. Both are listed on the login splash; run `snowcone-splash` to show it again.

## Settings

### `system`

| Option | Type | Default | |
|---|---|---|---|
| `hostName` | string | `"snowcone"` | |
| `userName` | string | `"user"` | built-in user |
| `userPwd` | string | `"snowcone"` | initial password, see below |
| `ssh.enable` | bool | `true` | SSH server; only the built-in user can log in, never root |
| `ssh.authorizedKeys` | list of strings | `[]` | public keys for the built-in user; once set, SSH password login is off |
| `splash.enable` | bool | `true` | login splash with logo, CPU/RAM/disk usage and the update commands; users can hide it with `touch ~/.hushlogin` |
| `gpu` | `nvidia` \| `amd` \| `intel` \| `none` | `"none"` | |
| `timeZone` | string | `"America/Los_Angeles"` | |
| `autoUpgrade.enable` | bool | `false` | rebuild daily |
| `autoUpgrade.repo` | string or `null` | `null` | flake holding this machine's config (`github:you/snowcone-fleet#host`); required for auto-upgrade, also used by `nixos-refresh` and `nixos-stage` |
| `autoUpgrade.autoReboot` | bool | `false` | reboot into upgrades between 01:00 and 05:00 |
| `hostId` | 8 hex chars or `null` | `null` | needed for ZFS; the installer makes one, or use [`scripts/gen-hostid.sh`](scripts/gen-hostid.sh) |
| `storage.media.path` | path | `"/nas"` | |
| `storage.media.device` | device or `null` | `null` | see Storage |
| `storage.downloads.path` | path | `"/nas/downloads"` | |
| `storage.downloads.device` | device or `null` | `null` | see Storage |

`userPwd` ends up in plain text in the Nix store, readable by anyone on the machine. Treat it as a first-boot password and change it with `passwd` (users are mutable). Until `ssh.authorizedKeys` is set it also works for SSH, so with the default `snowcone` password anyone on your network can log in. Set keys or change it soon after install.

### `apps`

| Option | Type | Default | |
|---|---|---|---|
| `mediaApp` | `plex` \| `jellyfin` \| `both` \| `none` | `"both"` | Tautulli comes with Plex. Jellyfin is set up automatically; Plex (and Seerr with Plex) needs manual setup, see [Plex and Seerr](#plex-and-seerr-manual-setup) |
| `jellyfinPassword` | string | `"snowcone"` | Jellyfin admin password (username `userName`), set by its first-run setup; also signs Seerr in to Jellyfin. Only used while Jellyfin has no admin, so change it in Jellyfin afterwards (it's in the Nix store) |
| `trackers` | bool | `false` | Sonarr `8989`, Radarr `7878`, Lidarr `8686`, Seerr `5055`, Prowlarr `9696`, Flaresolverr `8191` |
| `trackersPassword` | string | `"snowcone"` | first login for Sonarr, Radarr, Lidarr and Prowlarr; the username is `userName`. Only set while an app has no login, so change it in each app afterwards (it's in the Nix store) |
| `trackersPublicIndexers` | bool | `true` | add every public en-US torrent indexer Prowlarr knows (except XXX-only ones) to Prowlarr, tagged `flaresolverr`, see Trackers |
| `nginx.enable` | bool | `false` | reverse proxy, `<app>.<domainName>` for each enabled app, see below |
| `smb.enable` | bool | `false` | Windows file sharing, shows up under Network in Explorer |
| `smb.shares` | list of shares | `[]` | each is `{ name; path; access; guest; allowed; }`, see below |
| `nfs.enable` | bool | `false` | NFSv4 server on TCP `2049` |
| `nfs.shares` | list of shares | `[]` | each is `{ path; allowed; access; }`, see below |
| `sandbox.enable` | bool | `false` | planned |
| `docker.enable` | bool | `false` | Docker daemon + CLI; adds `userName` to the `docker` group (root-equivalent). Nvidia GPUs are exposed via CDI when `gpu = "nvidia"` |
| `docker.autoPrune.enable` | bool | `true` | scheduled `docker system prune`: removes stopped containers, unused networks, untagged images and build cache; volumes and tagged images are kept |
| `docker.autoPrune.dates` | systemd calendar | `"weekly"` | |
| `docker.registryMirrors` | list of URLs | `[]` | pull-through mirrors for Docker Hub only |
| `docker.insecureRegistries` | list of `host:port` | `[]` | registries reachable over HTTP / self-signed TLS |
| `adguard.enable` | bool | `false` | ad-blocking DNS on `53`, web UI on `webPort`, see below |
| `adguard.webPort` | port | `3000` | |
| `adguard.passwordHash` | bcrypt hash | hash of `"snowcone"` | web UI password; the username is `userName` |
| `adguard.upstreams` | list | Quad9 + Cloudflare (DoH) | where allowed queries go: IPs, `https://` or `tls://` |
| `downloader.qBittorrent.enable` | bool | `false` | WebUI on `8080`, saves to `storage.downloads.path` |
| `downloader.qBittorrent.webUIPassword_PBKDF2` | string | hash of `"snowcone"` | WebUI password as a PBKDF2 hash; the username is `userName` |
| `downloader.qBittorrent.webUIPassword` | string | `"snowcone"` | the same password in plain text, for the trackers to log in to qBittorrent; keep it in sync with the hash (it's in the Nix store) |
| `downloader.qBittorrent.authBypassSubnets` | list of CIDRs | `[]` | subnets that skip the WebUI login; empty = always log in |
| `downloader.qBittorrent.torrentingPort` | int | `57386` | peer port, not the WebUI |
| `downloader.qBittorrent.activeDownloads` | int | `4` | `-1` for no limit |
| `downloader.qBittorrent.seedRatio` | int | `2` | stop seeding at this ratio |
| `downloader.wireGuard.enable` | bool | `false` | put qBittorrent behind a VPN, see below |
| `downloader.wireGuard.configFile` | path or `null` | `null` | agenix-encrypted wg-quick `.conf` |
| `downloader.wireGuard.allowedIngress` | list of CIDRs | private ranges | who can reach the WebUI |

Ports: Plex `32400`, Tautulli `8181`, Jellyfin `8096`, qBittorrent `8080`, AdGuard `3000` (+ DNS `53`), nginx `80`/`443`.

### Trackers

With `trackers` on, the `mediarr-presets` service wires the apps together at boot, through their APIs:

- A first login (forms, username `userName`, password `trackersPassword`) in Sonarr, Radarr, Lidarr and Prowlarr. Done once per app (markers in `/var/lib/mediarr-presets`), and only if the app has no login or just the one Sonarr creates on first start (`sonarr`, with a random password printed in its log). Without one, Radarr/Lidarr/Prowlarr show an "Authentication Required" pop-up.
- Library folders: Sonarr `<media>/tv`, Radarr `<media>/movies`, Lidarr `<media>/music` (created as `userName:media`). Point Plex/Jellyfin libraries at the same folders.
- qBittorrent as the download client in Sonarr, Radarr, Lidarr and Prowlarr, when `downloader.qBittorrent.enable` (through the VPN namespace when WireGuard is on).
- Prowlarr: Sonarr, Radarr and Lidarr as applications, so indexers you add in Prowlarr show up in all three; FlareSolverr as an indexer proxy. It's only used by indexers with the `flaresolverr` tag, so give that tag to indexers behind Cloudflare.
- Seerr: Radarr and Sonarr as its request servers (the `HD-1080p` profile and the library folders above, as the defaults), so approved requests go straight to them. Written into its `settings.json` with Seerr briefly stopped, since its API only works once it has been set up. Only done while Seerr has no Radarr (or Sonarr) server.
- Seerr's setup, when Jellyfin is on: it signs in to Seerr with the Jellyfin admin (`userName` / `jellyfinPassword`), which makes that account Seerr's admin and Jellyfin its media server, turns on the Movies and Shows libraries, and finishes setup. Log in to Seerr with your Jellyfin account. Only while Seerr has never been set up. With Plex, Seerr needs manual setup: see [Plex and Seerr](#plex-and-seerr-manual-setup).

With `trackersPublicIndexers` on (the default), the `prowlarr-indexers` service then adds every public torrent indexer Prowlarr has a definition for whose language is en-US, skipping ones whose categories are all XXX. Each gets the `flaresolverr` tag, so FlareSolverr steps in when a site is behind Cloudflare, and Prowlarr syncs them to Sonarr/Radarr/Lidarr by category. Indexers that need setup before they can work (generic RSS feeds with no URL, local services, I2P/Tor sites) are left out. Prowlarr tests each site as it is added and refuses ones it can't reach (down, rate limited, Cloudflare not solved); those are logged (`journalctl -u prowlarr-indexers`) and retried on the next boots, up to 3 runs; after that they are left alone (delete a site's line in `/var/lib/prowlarr-indexers/refused` to try it again). Each definition is added once (list in `/var/lib/prowlarr-indexers/added`), so indexers you delete in Prowlarr stay deleted, while new definitions from Prowlarr updates are picked up. The first run adds about 40 indexers and takes several minutes.

It only adds what's missing and never changes or removes anything, so edits you make in the apps stick. To redo a preset, delete it in the app and run `systemctl restart mediarr-presets`. If `webUIPassword` doesn't match the WebUI password, the trackers' failed logins can get qBittorrent to ban the host's address, which nginx shares.

#### Plex and Seerr: manual setup

Snowcone can't set up Plex, or Seerr with Plex, for you. Plex accounts live at plex.tv, not on your server: claiming a Plex server and signing in to Seerr with Plex both go through a plex.tv sign-in in your browser (with your Plex password and any two-factor code), and there's no local admin account a boot service could create. Jellyfin keeps its accounts on the server, which is why it's fully automatic.

With `mediaApp = "plex"`, do this once after the first boot:

1. Open Plex at `http://<server>:32400/web`, sign in with your Plex account and claim the server. Add libraries for `<media>/movies` (Movies) and `<media>/tv` (TV Shows), plus `<media>/music` if you use Lidarr.
2. Open Seerr at `http://<server>:5055` and choose **Sign in with Plex**. Your Plex account becomes Seerr's admin.
3. Pick your server, sync the libraries and turn on Movies and TV Shows.
4. In the services step, Radarr and Sonarr are already there (added by `mediarr-presets`): finish the wizard.

With `mediaApp = "both"`, Seerr is set up with Jellyfin automatically. Seerr works with one media server at a time, so Plex can't be added to it alongside Jellyfin; Plex itself still needs step 1.

### Jellyfin

With Jellyfin on (`mediaApp = "jellyfin"` or `"both"`), the `jellyfin-presets` service sets it up at boot, through its API:

- The first-run wizard: server name `hostName`, English (US), and an admin account, username `userName`, password `jellyfinPassword`. Only while the wizard hasn't been done, so a password changed in Jellyfin sticks.
- Libraries: Movies `<media>/movies`, Shows `<media>/tv`, Music `<media>/music`, the same folders Radarr, Sonarr and Lidarr fill. Each is added only if no library uses that folder yet.

It only adds what's missing and never changes or removes anything. To redo a library, delete it in Jellyfin and run `systemctl restart jellyfin-presets`.

### NFS

Each share is a folder, who can mount it, and whether they can write:

```nix
apps.nfs = {
  enable = true;
  shares = [
    { path = "/nas/media"; access = "ro"; } # allowed defaults to the private ranges
    { path = "/nas/backup"; allowed = [ "192.168.1.20" ]; access = "rw"; }
  ];
};
```

| Field | Type | Default | |
|---|---|---|---|
| `path` | path | required | created if missing |
| `allowed` | list of IPs / CIDRs / hostnames | private ranges | |
| `access` | `rw` \| `ro` | `"ro"` | |

Only NFSv4 is served, so mount with `mount -t nfs4 snowcone:/nas/media /mnt/media`. NFS trusts the client's user IDs: files written over an `rw` share belong to the client user's UID, so keep UIDs (or groups) the same across machines. Root on a client is treated as `nobody`.

### SMB

Windows file sharing. The server shows up under **Network** in Windows Explorer, and `\\snowcone` works by name.

```nix
apps.smb = {
  enable = true;
  shares = [
    { name = "Media"; path = "/nas/media"; guest = true; } # anyone on the LAN can read
    { name = "Backup"; path = "/nas/backup"; access = "rw"; allowed = [ "192.168.1.0/24" ]; }
  ];
};
```

| Field | Type | Default | |
|---|---|---|---|
| `name` | letters, digits, `_ . -` | required | `\\snowcone\<name>` |
| `path` | path | required | created if missing |
| `access` | `rw` \| `ro` | `"ro"` | whether the built-in user can write |
| `guest` | bool | `false` | read without logging in; guests can never write |
| `allowed` | list of IPs / CIDRs / hostnames | private ranges | |

Log in as `userName`. The SMB password is separate from the Linux one: it starts as `userPwd`, and you change it with `smbpasswd` (rebuilds won't reset it). New files are group `media`, so Plex, Jellyfin and the trackers can use them.

Recent Windows (11 24H2 Pro, and Enterprise/Education since Windows 10) blocks guest access by default, so a `guest` share may refuse to open there. Logging in as `userName` always works.

Ports: TCP `139`/`445`, UDP `137`/`138`, and TCP `5357` + UDP `3702` for discovery.

### AdGuard Home

A DNS server that blocks ads and trackers for every device on your network, phones and smart TVs included.

```nix
apps.adguard.enable = true;
```

Then, in your router's DHCP settings, set the DNS server to this machine's IP. Devices pick it up the next time they renew their lease (or reconnect to Wi-Fi). The web UI is at `http://snowcone:3000`: log in as `userName`, password `snowcone` until you set `passwordHash`.

```sh
mkpasswd -m bcrypt   # paste the output into apps.adguard.passwordHash
```

The login, ports and upstreams come from `settings.nix` and are re-applied on every restart. Blocklists, custom rules, clients and everything else you change in the web UI are kept. Give the machine a fixed IP (a DHCP reservation on the router) so DNS doesn't move out from under your network.

### Nginx

A reverse proxy that gives every enabled app its own name: `sonarr.home.example.com`, `jellyfin.home.example.com`, and so on.

```nix
apps.nginx = {
  enable = true;
  domainName = "home.example.com";
};
```

Point `*.home.example.com` and `home.example.com` at this machine's LAN IP in your DNS. With AdGuard on, that's a DNS rewrite in its web UI (Filters → DNS rewrites). On the LAN, the bare domain, the machine's IP and any unknown name get a page linking to every site (`homepage = false` drops those requests instead). From the internet they're always dropped.

Built-in sites, when their app is enabled: `sonarr`, `radarr`, `lidarr`, `seerr`, `prowlarr`, `qbit`, `plex`, `tautulli`, `jellyfin`, `adguard`. Add your own with `sites`, as name = upstream URL. Reusing a built-in name replaces it:

```nix
apps.nginx.sites = {
  homeassistant = "http://127.0.0.1:8123";
  nas = "http://192.168.1.20:5000";
};
```

Everything is LAN-only. Requests from outside the private ranges have their connection closed with no response. To open a site to the internet, list its full name in `externalEndpoints`, forward ports 80 and 443 to this machine on your router, and give the name a public DNS record pointing at your home's public IP. Only do this for apps with their own login (Jellyfin, Plex, Seerr); the *arrs and qBittorrent shouldn't be on the internet.

```nix
apps.nginx.externalEndpoints = [ "jellyfin.home.example.com" ];
```

LAN-only works by the client's address, so the router has to pass internet clients' real addresses through. Most do. Some (often ISP-supplied routers in "NAT loopback" or "DMZ" modes) rewrite forwarded traffic to come from the router's own LAN address, and then every internet request looks local. Check once after forwarding: from a phone on mobile data, open a LAN-only site. It should fail to load; `/var/log/nginx/access.log` should show your mobile IP, not `192.168.x.1`.

qBittorrent's `authBypassSubnets` doesn't apply through `qbit.<domainName>`: qBittorrent sees nginx's address, not the client's, so it always asks for a login there.

Certificates come from Let's Encrypt. There are two ways:

- **DNS-01 (recommended).** Set `acme.dnsProvider` and `acme.credentialsFile`, and one wildcard certificate covers every site: all of them are HTTPS, LAN ones included, and getting it needs no ports forwarded. Needs a domain at a DNS provider [lego supports](https://go-acme.github.io/lego/dns/) with an API token.
- **HTTP-01.** Leave `dnsProvider` unset. Only `externalEndpoints` get certificates, which needs ports 80 and 443 forwarded. LAN-only sites stay plain HTTP.

DNS-01 also keeps your site names private. Every certificate is published in public Certificate Transparency logs, and scanners watch them: a certificate for `jellyfin.home.example.com` gets probed minutes after it's issued. A wildcard only shows `*.home.example.com`.

```nix
apps.nginx.acme = {
  email = "you@example.com";
  dnsProvider = "cloudflare";
  credentialsFile = ./secrets/acme-dns.age; # agenix: CF_DNS_API_TOKEN=...
};
```

The credentials file is an environment file with the variables lego wants for your provider (listed on its page for the provider), encrypted with agenix like the WireGuard config.

#### Hardening

On by default for `externalEndpoints` (LAN-only sites are untouched):

- **Login rate limit.** The login URLs of the built-in apps allow `loginRate` attempts per IP (10 a minute, plus a burst of 5); past that, HTTP 429. Only the login URLs: Jellyfin and Plex make dozens of requests per page, so the rest of the site isn't limited. Plex logs in through plex.tv, and your own `sites` don't have a known login URL, so neither gets one.
- **Security headers.** HSTS (browsers won't fall back to plain HTTP), `nosniff`, `X-Frame-Options: SAMEORIGIN` and `Referrer-Policy: same-origin`.
- **Scanner paths dropped.** Dotfiles (`/.env`, `/.git/`), `.php`/`.asp`/`.cgi`, `/wp-*`, `/phpmyadmin` and similar get no response. None of these apps serve them.
- **fail2ban.** An internet client that gets dropped (scanner paths, LAN-only sites, requests by IP) or hits the login limit 3 times in 10 minutes is banned at the firewall on every port for 1 hour, doubling each repeat (up to ~5 days). Private ranges are never banned. This also turns on fail2ban's SSH jail. `sudo fail2ban-client status snowcone-nginx` lists the bans; `sudo fail2ban-client unban <ip>` lifts one.

```nix
apps.nginx.hardening = {
  # enable = false;     # all of the above off
  # loginRate = "5r/m"; # stricter
  # fail2ban = false;   # keep the rest, no bans
};
```

No web application firewall (ModSecurity) is included: it mostly protects PHP-style apps and trips over the Jellyfin and Plex APIs. Safest of all is exposing nothing and reaching home over WireGuard or Tailscale, if everyone using the server can run a VPN client.

| Option | Type | Default | |
|---|---|---|---|
| `domainName` | domain or `null` | `null` | required |
| `homepage` | bool | `true` | links page on the bare domain / IP |
| `sites` | attrs of URLs | `{}` | extra sites, `<name>.<domainName>` |
| `externalEndpoints` | list of full names | `[]` | sites reachable from the internet |
| `hardening.enable` | bool | `true` | rate limit, headers, scanner paths for `externalEndpoints` |
| `hardening.loginRate` | nginx rate | `"10r/m"` | login attempts per IP, e.g. `"5r/m"`, `"1r/s"` |
| `hardening.fail2ban` | bool | `true` | ban repeat offenders at the firewall |
| `acme.email` | string or `null` | `null` | Let's Encrypt contact |
| `acme.dnsProvider` | lego provider or `null` | `null` | set for a wildcard cert over DNS-01 |
| `acme.credentialsFile` | path or `null` | `null` | agenix env file, required with `dnsProvider` |

Ports: TCP `80`/`443`.

### VPN

The VPN is a split tunnel. qBittorrent runs in its own network namespace (via [VPN-Confinement](https://github.com/Maroka-chan/VPN-Confinement)), and its only way out is the tunnel. Nothing else on the machine uses the VPN: Plex, Jellyfin, SSH and upgrades go out normally. If the tunnel drops, qBittorrent has no internet at all instead of falling back to your real IP.

Download a WireGuard config from your provider, encrypt it with agenix, and point at it:

```nix
apps.downloader = {
  qBittorrent.enable = true;
  wireGuard = {
    enable = true;
    configFile = ./secrets/wg0.conf.age;
  };
};
```

The WebUI is still at `<machine>:8080`, forwarded into the namespace, for clients in `allowedIngress` (the private ranges by default).

The file needs `Address`, `DNS` and a `[Peer]`. `AllowedIPs = 0.0.0.0/0` is fine: it only applies inside the namespace. `PostUp`, `Table` and the like are ignored. Never use an unencrypted `.conf` here, since it would be copied into the world-readable Nix store.

Rebuilding doesn't reload a changed config. After swapping the file, run `systemctl restart snowvpn-tunnel` (new server or key) or `systemctl reload snowvpn` (new address or DNS).

`torrentingPort` only accepts incoming peers if your provider forwards that port to you. Mullvad doesn't; Proton does over NAT-PMP.

### Secrets

Snowcone machines decrypt agenix secrets with the private key at `/home/<userName>/.ssh/<hostName>`. The live CD installer can create it (see above). For a machine set up by hand, make it yourself and add the public key to that host's recipients in `secrets.nix`:

```sh
ssh-keygen -t ed25519 -N "" -C "user@living-room" -f /home/user/.ssh/living-room
```

Back the key up, or plan to re-key (`agenix -r`) with a new one if the machine is ever rebuilt.

Adding a secret, e.g. the nginx DNS-01 credentials: list it in `secrets/secrets.nix` with the hosts that may read it, create it with `agenix -e`, and point the setting at the `.age` file.

```nix
# secrets/secrets.nix
let
  living-room = "ssh-ed25519 AAAA..."; # /home/user/.ssh/living-room.pub
in
{
  "acme-dns.age".publicKeys = [ living-room ];
  "wg0.conf.age".publicKeys = [ living-room ];
}
```

```sh
cd secrets && agenix -e acme-dns.age   # opens $EDITOR; type CF_DNS_API_TOKEN=... and save
```

Then `apps.nginx.acme.credentialsFile = ./secrets/acme-dns.age;`. Only the encrypted file goes in git.

### Storage

`storage.media` and `storage.downloads` are each either a plain folder or their own disk. With `device = null` the path is just a folder on whatever filesystem already holds it. With the defaults (`/nas`, `/nas/downloads`, no devices) everything sits on the system disk. Give media its own disk and downloads move onto it too, since `/nas/downloads` is under `/nas`.

A device is `{ fsType; source; }`, where `source` is something stable like `/dev/disk/by-label/media` or `/dev/disk/by-uuid/...`. For ZFS, `source` is a pool or dataset (`"tank"`, `"tank/media"`) with `mountpoint=legacy`, and `system.hostId` has to be set.

Allowed filesystems: `btrfs`, `xfs`, `ext4`, `zfs`, `ntfs`, `exfat`. btrfs or ZFS make sense for media. xfs is good for a torrent cache since it skips copy-on-write. ext4, NTFS and exFAT are there so you can bring an existing disk over without wiping it; the installer only creates btrfs, xfs and ZFS.

```nix
# media on a ZFS pool, torrents on their own xfs disk
system = {
  hostId = "8425e349";
  storage = {
    media.device = { fsType = "zfs"; source = "tank/media"; };
    downloads = {
      path = "/cache";
      device = { fsType = "xfs"; source = "/dev/disk/by-label/cache"; };
    };
  };
};
```

Data disks are mounted `nofail`, so a dead disk won't stop the machine booting. Plex, Jellyfin, the *arrs and qBittorrent won't start until their storage is mounted, so they can't fill up the root disk by writing into an empty mount point. Both paths are created as `user:media`, mode `2775`.

NTFS and exFAT can't store Linux permissions, so they're mounted as the built-in user and the `media` group. Configuring one pins that user's uid to 1000 and the group's gid to 2000. Linux also can't properly repair either one after a crash, so treat them as a way to move data in, not somewhere to keep it. If Windows was hibernated or had Fast Startup on, the NTFS volume will be marked dirty and only mounts read-only. Shut Windows down fully, or run `sudo ntfsfix /dev/sdX1`.

## Running several machines

Snowcone works as a library. For more than one machine, keep a private repo with snowcone as an input and a folder per host:

```
snowcone-fleet/
├── flake.nix
├── flake.lock      # pins the snowcone version for every machine
├── secrets/        # agenix
└── hosts/
    ├── living-room/{settings,hardware}.nix
    └── lake-house/{settings,hardware}.nix
```

```nix
{
  inputs.snowcone.url = "github:jimurrito/snowcone";

  outputs = { snowcone, ... }:
    let
      mkHost = name: snowcone.lib.mkSnowcone {
        system = "x86_64-linux";
        settings = import ./hosts/${name}/settings.nix;
        extraModules = [ ./hosts/${name}/hardware.nix ];
      };
    in {
      nixosConfigurations = {
        living-room = mkHost "living-room";
        lake-house = mkHost "lake-house";
      };
    };
}
```

Point each machine's `autoUpgrade.repo` at its own entry (`github:you/snowcone-fleet#living-room`). Updating snowcone everywhere is then a lockfile bump and a push. Rolling back is reverting that commit. To check a host builds before the machines pull it:

```sh
nix build .#nixosConfigurations.living-room.config.system.build.toplevel
```

## Flake outputs

- `lib.mkSnowcone { system, settings, extraModules ? [] }`: builds a `nixosSystem`. This is the main entry point.
- `nixosModules.hardware-x86_64`: generic x86_64 hardware. systemd-boot, btrfs root on label `nixos`, `boot` and `swap` labels, Intel/AMD microcode, virtio drivers for VMs.
- `templates.default`: the starter used by `nix flake init`.
- `nixosConfigurations.livecd`: the installer ISO.
- `nixosConfigurations.custom_x86_64`: test build from [`examples/settings.nix`](examples/settings.nix).
- `nixosConfigurations.custom_arm64`: experimental aarch64 SD image.

## Layout

```
builders/     mkSnowcone.nix (settings -> nixosSystem), options.nix (the schema)
components/   NixOS modules: common, storage, hw-conf, gpu/, mediaServers/, apps/, filesharing/, virt/
installer/    the live CD module and snowcone-install
scripts/      gen-hostid.sh, test-installer-vm.sh
examples/     settings for the test builds
template/     nix flake init starter
secrets/      agenix recipients for this repo's own test builds (example only)
assets/       banner
docs/         the GitHub Pages site (plain HTML, no build step)
.forgejo/     CI: release-livecd.yaml builds the ISO and publishes it to GitHub releases
```

## Development

Check that the test build still evaluates:

```sh
nix eval .#nixosConfigurations.custom_x86_64.config.system.build.toplevel.drvPath
```

Try a machine config against a local checkout:

```sh
nix eval .#nixosConfigurations.snowcone.config.system.build.toplevel.drvPath \
  --override-input snowcone path:/path/to/snowcone
```

Flakes only see files git knows about, so `git add` new files first. If `nixos-rebuild` or `nh` just says *"does not provide attribute"*, the `nix eval` above will show the real error.

Components are plain NixOS modules. Machine settings come in through the `settings` argument, already validated and with defaults filled in:

```nix
{ settings, ... }:
{
  users.users.${settings.system.userName}.extraGroups = [ "media" ];
}
```

### Testing the installer

`scripts/test-installer-vm.sh` builds the ISO and boots it in a UEFI QEMU VM with blank disks (`/dev/vda` for the system, `/dev/vdb` and up for data). It only needs Nix; QEMU comes from the `nix-shell` shebang.

```sh
scripts/test-installer-vm.sh             # fresh ISO, reuse last run's disks
scripts/test-installer-vm.sh --wipe      # fresh ISO, blank disks
scripts/test-installer-vm.sh --no-build  # reuse the last ISO
scripts/test-installer-vm.sh --no-iso    # boot what you installed
VM_DATA_DISKS=4 VM_DATA_SIZE=8G scripts/test-installer-vm.sh --wipe   # enough disks for raidz2
```

VM files go in `.vm/`. `VM_MEM`, `VM_CPUS`, `VM_SYS_SIZE`, `VM_DATA_SIZE` and `VM_DISPLAY` do what they say. SSH is forwarded to port 2222 (`ssh -p 2222 root@localhost`, password `snowcone`). Anything after `--` goes straight to QEMU.

### Releases

[`.forgejo/workflows/release-livecd.yaml`](.forgejo/workflows/release-livecd.yaml) builds the live CD on Jan 1 and Jul 1, or when run by hand from the Actions tab. It tags the commit `livecd-YYYY.MM.DD` (`.2`, `.3`, … for reruns on the same day), pushes the tag to Forgejo and GitHub, and publishes a GitHub release with `snowcone-<tag>.zip`, `snowcone-<tag>.tar.gz` and `SHA256SUMS`. It needs the `GH_RELEASE_TOKEN` secret (a fine-grained GitHub PAT with "Contents: read and write"). `RELEASE_TOKEN` and `vars.GITHUB_REPO` are optional. The workflow's header has the details.

### Website

[`docs/`](docs/) is the GitHub Pages site, served from `main` → `/docs`. It's plain HTML and CSS: edit the files and push. `docs/release.js` reads the newest `livecd-*` release from the GitHub API to link its files directly. Without it, the links fall back to `releases/latest`. `docs/banner.svg` is a copy of `assets/banner.svg`, since Pages only serves files inside `docs/`. Keep the site's install guide and FAQ in step with this README.

## Todo

- Finish the sandbox VM component
- Hardware support for aarch64 boards
- Have the installer commit the generated settings to your repo instead of printing them
