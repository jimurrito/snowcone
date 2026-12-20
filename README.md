<p align="center">
  <img src="assets/banner.svg" alt="snowcone — NixOS media servers for the whole family" width="100%">
</p>

<p align="center">
  <a href="https://nixos.org"><img src="https://img.shields.io/badge/NixOS-26.11-5277C3?style=for-the-badge&logo=nixos&logoColor=white" alt="NixOS 26.11"></a>
  <a href="https://nixos.wiki/wiki/Flakes"><img src="https://img.shields.io/badge/Nix-flakes-7EBAE4?style=for-the-badge&logo=nixos&logoColor=white" alt="Nix flakes"></a>
  <img src="https://img.shields.io/badge/arch-x86__64%20%7C%20aarch64*-informational?style=for-the-badge" alt="x86_64 | aarch64 (experimental)">
  <br>
  <a href="https://www.plex.tv"><img src="https://img.shields.io/badge/Plex-supported-EBAF00?style=for-the-badge&logo=plex&logoColor=white" alt="Plex"></a>
  <a href="https://jellyfin.org"><img src="https://img.shields.io/badge/Jellyfin-supported-00A4DC?style=for-the-badge&logo=jellyfin&logoColor=white" alt="Jellyfin"></a>
  <img src="https://img.shields.io/badge/status-work%20in%20progress-orange?style=for-the-badge" alt="Work in progress">
</p>

---

**snowcone** is a NixOS flake for building simple, low-maintenance media servers. One repo holds all the logic. Each machine only needs a short `settings.nix` describing what it should be. Set a server up once, and it keeps itself up to date: you manage every machine from one place, and the people using them just get a media server that works.

```nix
# settings.nix — this is all a machine needs to know about itself
{
  system = {
    hostName = "living-room";
    gpu = "intel";
    timeZone = "America/Chicago";
  };
  apps.mediaApp = "jellyfin";
}
```

## ✨ Features

- **One settings file per machine.** Pick a GPU, a media server and optional apps. Snowcone works out which modules to include.
- **Validated config.** Settings are checked against a schema, [`builders/options.nix`](builders/options.nix), so a typo fails the build with a clear error instead of silently doing the wrong thing.
- **GPU drivers handled for you.** Supports `nvidia`, `amd`, `intel` and `none`, using [nixos-hardware](https://github.com/NixOS/nixos-hardware).
- **Plex, Jellyfin, or both.** Tautulli comes along with Plex.
- **Automatic upgrades.** Machines rebuild from their own flake on a schedule. If an upgrade breaks something, reboot and pick the previous generation.
- **Secrets with [agenix](https://github.com/ryantm/agenix)** and user dotfiles with [home-manager](https://github.com/nix-community/home-manager), included by default.

## 🚀 Quick start

Create a machine config from the template:

```sh
mkdir snowcone-host && cd snowcone-host
nix flake init -t github:jimurrito/snowcone
```

That gives you three files:

| File | What it's for |
|---|---|
| `flake.nix` | Uses snowcone as an input and builds `nixosConfigurations.snowcone`. Rarely needs changes. |
| `settings.nix` | This machine's choices. **Edit this.** |
| `hardware.nix` | This machine's disks and kernel modules. Leave it empty to use snowcone's generic x86_64 hardware module, or replace it with the output of `nixos-generate-config --show-hardware-config`. |

Then build and switch:

```sh
sudo nixos-rebuild boot --flake .#snowcone
```

### Installing on a fresh machine

Build the live CD and boot it on the target machine (UEFI):

```sh
nix build .#nixosConfigurations.livecd.config.system.build.isoImage
```

The installer starts automatically on tty1 (`snowcone-install` restarts it). It asks for your `repo#host`, shows that host's settings, lets you pick a disk for each filesystem the config declares (by label: `nixos`, `boot`, `swap`, plus any data disks), and runs `nixos-install` after you type `ERASE` on the summary screen. Use `snowcone-install --dry-run` to walk through it without touching disks.

Upgrading means bumping the lockfile and rebuilding:

```sh
nix flake update snowcone
sudo nixos-rebuild boot --flake .#snowcone
```

> [!TIP]
> Use `boot` rather than `switch` on machines other people use. Changes take effect on the next reboot instead of in the middle of a movie.

## ⚙️ Settings

Everything in `settings.nix` is checked against [`builders/options.nix`](builders/options.nix).

### `system`

| Option | Type | Default | Description |
|---|---|---|---|
| `hostName` | string | `"snowcone"` | Machine hostname |
| `userName` | string | `"user"` | Built-in user account |
| `userPwd` | string | `"snowcone"` | Password for the built-in user |
| `gpu` | `nvidia` \| `amd` \| `intel` \| `none` | `"none"` | GPU driver stack |
| `timeZone` | string | `"America/Los_Angeles"` | Time zone, e.g. `"America/Chicago"` |
| `autoUpgrade.enable` | bool | `false` | Rebuild automatically every day |
| `autoUpgrade.repo` | string | `"github:/jimurrito/snowcone#custom_x86_64"` | Flake to upgrade from, e.g. `"/etc/nixos#snowcone"` |
| `autoUpgrade.autoReboot` | bool | `false` | Reboot into upgrades between 01:00 and 05:00 |
| `mediaDir` | string | `"/nas"` | Where media is stored *(not used yet)* |
| `downloadDir` | string | `"/nas"` | Where downloads go *(not used yet)* |

> [!WARNING]
> `userPwd` is stored in plain text in the Nix store, where any user on the machine can read it. Treat it as an initial password and change it after the first boot (`users.mutableUsers` is enabled).

### `apps`

| Option | Type | Default | Description |
|---|---|---|---|
| `mediaApp` | `plex` \| `jellyfin` \| `both` \| `none` | `"both"` | Media server(s) to run |
| `nginx.enable` | bool | `false` | Reverse proxy *(planned)* |
| `smb.enable` | bool | `false` | SMB file sharing *(in progress)* |
| `nfs.enable` | bool | `false` | NFS file sharing *(in progress)* |
| `sandbox.enable` | bool | `false` | Sandbox VM *(planned)* |
| `docker.enable` | bool | `false` | Docker *(planned)* |

### Ports

| Service | Port(s) |
|---|---|
| Plex | `32400` |
| Tautulli | `8181` |
| Jellyfin | `8096` |

## 🏠 Managing many machines

Snowcone is designed to be used as a **library**. For several machines, keep a private "fleet" repo that has snowcone as an input and holds one folder per host:

```
snowcone-fleet/            (private)
├── flake.nix
├── flake.lock             ← pins the snowcone version the whole fleet runs
├── secrets/               ← agenix secrets, per-host recipients
└── hosts/
    ├── living-room/
    │   ├── settings.nix
    │   └── hardware.nix
    └── lake-house/
        ├── settings.nix
        └── hardware.nix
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

Point each machine's `autoUpgrade.repo` at its own host, e.g. `github:you/snowcone-fleet#living-room`, and the fleet manages itself:

- **Roll out:** bump snowcone in the fleet's `flake.lock` and push.
- **Roll back:** revert that commit.
- **Change one machine:** edit `hosts/<name>/settings.nix` and push.
- **Test before anyone pulls:** `nix build .#nixosConfigurations.living-room.config.system.build.toplevel`

## 📦 Flake outputs

| Output | Description |
|---|---|
| `lib.mkSnowcone` | `{ system, settings, extraModules ? [] } -> nixosSystem`. The main entry point. |
| `nixosModules.hardware-x86_64` | Generic x86_64 hardware config: systemd-boot, btrfs root on label `nixos`, `boot` and `swap` labels, Intel and AMD microcode. |
| `templates.default` | Machine config starter (`flake.nix`, `settings.nix`, `hardware.nix`). |
| `nixosConfigurations.custom_x86_64` | Test build using [`examples/settings.nix`](examples/settings.nix). |
| `nixosConfigurations.custom_arm64` | Experimental SD-card image for aarch64. |

## 🗂️ Repository layout

```
.
├── flake.nix              # public outputs
├── builders/
│   ├── mkSnowcone.nix     # settings → nixosSystem
│   └── options.nix        # settings schema, defaults and validation
├── components/
│   ├── common.nix         # base system: user, nix, auto-upgrade, journald
│   ├── hw-conf.nix        # generic x86_64 hardware
│   ├── gpu/               # nvidia / amd / intel
│   ├── mediaServers/      # plex / jellyfin
│   ├── apps/              # *arr stack, nginx, seerr
│   ├── filesharing/       # smb / nfs
│   └── virt/              # docker / sandbox vm
├── examples/settings.nix  # settings used by the test builds
└── template/              # `nix flake init -t` starter
```

## 🛠️ Development

Check that the test build evaluates:

```sh
nix eval .#nixosConfigurations.custom_x86_64.config.system.build.toplevel.drvPath
```

Test a machine config against your local checkout instead of the published flake:

```sh
nix eval .#nixosConfigurations.snowcone.config.system.build.toplevel.drvPath \
  --override-input snowcone path:/path/to/snowcone
```

> [!NOTE]
> Flakes only see files tracked by git, so `git add` new files before evaluating. If `nh` or `nixos-rebuild` reports *"does not provide attribute …"*, run the `nix eval` command above to see the real error.

**Writing a component:** components are plain NixOS modules. Read machine settings from the `settings` argument (already validated and defaulted). Don't use wrapper functions:

```nix
{ settings, ... }:
{
  users.users.${settings.system.userName}.extraGroups = [ "media" ];
}
```

## 🗺️ Roadmap

- [x] Settings-driven builds with a validated schema
- [x] `lib.mkSnowcone` and a machine template
- [ ] Installer ISO that detects hardware, asks a few questions, formats the data disk and writes the machine config
- [ ] Wire up `mediaDir` and `downloadDir`
- [ ] Finish the nginx, SMB, NFS, Docker and sandbox VM components
- [ ] Hardware support for aarch64 boards
