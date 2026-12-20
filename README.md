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

The installer starts automatically on tty1 (`snowcone-install` restarts it). It asks for your `repo#host`, shows that host's settings, lets you pick the system disk (it creates the labels the config expects: `nixos`, `boot`, `swap`), then sets up data disks: single-disk btrfs or xfs, btrfs raid1, ZFS mirror, ZFS raidz1/raidz2, or keep an existing disk as-is (including NTFS and exFAT, with a check for NTFS volumes Windows left dirty). Each new disk gets a role: the *media library* and *download cache* become `settings.nix` lines (`system.storage.media` / `.downloads`, plus `hostId` for ZFS), and *other* disks (backups, extra space; as many as you like) become a `hardware.nix` snippet. Both are shown at the end and saved to `/etc/snowcone/` on the new system. It then runs `nixos-install` after you type `ERASE` on the summary screen. Use `snowcone-install --dry-run` to walk through it without touching disks.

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
| `hostId` | 8 hex chars \| `null` | `null` | `networking.hostId`. Required when any storage uses ZFS; the installer generates one, or run [`scripts/gen-hostid.sh`](scripts/gen-hostid.sh) |
| `storage.media.path` | absolute path | `"/nas"` | Where the media library lives |
| `storage.media.device` | device \| `null` | `null` | Dedicated disk for media (see below) |
| `storage.downloads.path` | absolute path | `"/nas/downloads"` | Where in-progress downloads live |
| `storage.downloads.device` | device \| `null` | `null` | Dedicated disk for downloads (see below) |

> [!WARNING]
> `userPwd` is stored in plain text in the Nix store, where any user on the machine can read it. Treat it as an initial password and change it after the first boot (`users.mutableUsers` is enabled).

### `system.storage`

Each storage path is either a plain folder or its own disk. With `device = null`, the path is just a folder on whichever filesystem already holds it: the root disk, or the media disk if the path sits under `storage.media.path`. So the defaults (`/nas` and `/nas/downloads`, no devices) put everything on the system disk, and adding a media device moves downloads onto it too.

A device is `{ fsType; source; }`. `source` is a stable device path such as `"/dev/disk/by-label/media"` or `"/dev/disk/by-uuid/…"`, except for ZFS. Any filesystem works for either path:

| `fsType` | Good for | Notes |
|---|---|---|
| `btrfs` | media | Checksums and snapshots. A multi-disk btrfs raid1 is mounted by its label too. |
| `xfs` | downloads | No copy-on-write, so it suits a busy torrent cache. |
| `zfs` | media | `source` is a pool or dataset, e.g. `"tank"` or `"tank/media"`. Mounted by the config, so the dataset should use `mountpoint=legacy`. Needs `system.hostId`. |
| `ext4` | either | Fine for a disk brought over from another Linux machine. |
| `ntfs` | bringing data over | A disk from a Windows PC, mounted with the in-kernel `ntfs3` driver. |
| `exfat` | bringing data over | USB drives and cameras. |

The installer only *creates* btrfs, xfs and ZFS. ext4, NTFS and exFAT are for disks that already hold data.

How storage is mounted:

- **Missing disks don't block boot.** Data disks are mounted with `nofail`, so the machine still comes up (and stays reachable over SSH).
- **Media apps wait for their storage.** Plex, Jellyfin, the *arrs and qBittorrent get `RequiresMountsFor` both storage paths. If a disk is missing, they stay stopped instead of filling the root disk through an empty mount point.
- **Folders are created for you.** Both paths are created as `user:media` with mode `2775`, so everything in the `media` group can write there.

> [!WARNING]
> **NTFS and exFAT** can't store Linux owners or permissions. Snowcone mounts them as the built-in user and the `media` group: it pins that user's uid to 1000 and the group's gid to 2000 when one of these disks is configured. They also recover poorly from crashes and power cuts, since Linux has no full repair tool for them. Use them to bring existing media over, then move it to btrfs, xfs or ZFS.
>
> If Windows was hibernated or used *Fast Startup*, NTFS is left marked "dirty" and Linux refuses to mount it read-write. Boot Windows and shut down fully, or run `sudo ntfsfix /dev/sdX1` (included when an NTFS disk is configured).

```nix
# settings.nix: media on a ZFS pool, torrents on their own xfs disk
system = {
  hostId = "8425e349";
  storage = {
    media = {
      path = "/nas";
      device = { fsType = "zfs"; source = "tank/media"; };
    };
    downloads = {
      path = "/cache";
      device = { fsType = "xfs"; source = "/dev/disk/by-label/cache"; };
    };
  };
};
```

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
│   ├── storage.nix        # media/download disks from system.storage
│   ├── hw-conf.nix        # generic x86_64 hardware
│   ├── gpu/               # nvidia / amd / intel
│   ├── mediaServers/      # plex / jellyfin
│   ├── apps/              # *arr stack, nginx, seerr
│   ├── filesharing/       # smb / nfs
│   └── virt/              # docker / sandbox vm
├── scripts/
│   ├── gen-hostid.sh      # generate system.hostId for ZFS
│   └── test-installer-vm.sh # boot the live CD in a QEMU VM to test the installer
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

**Testing the installer:** `scripts/test-installer-vm.sh` builds a fresh live CD ISO and boots it in a UEFI QEMU VM with blank virtio disks: `/dev/vda` (system) plus `/dev/vdb`, `/dev/vdc`, … (data; one by default). It only needs Nix, because its `nix-shell` shebang pulls in QEMU.

```sh
scripts/test-installer-vm.sh             # fresh ISO, keep the VM disks from last time
scripts/test-installer-vm.sh --wipe      # fresh ISO and blank disks
scripts/test-installer-vm.sh --no-build  # reuse the last ISO
scripts/test-installer-vm.sh --no-iso    # boot what you installed
```

VM files live in `.vm/` (gitignored). Set `VM_DATA_DISKS` (1-8) for more data disks: 2 for a mirror, 3 for raidz1, 4 for raidz2, e.g. `VM_DATA_DISKS=4 VM_DATA_SIZE=8G scripts/test-installer-vm.sh --wipe`. Memory, CPUs, disk sizes and display can be changed with `VM_MEM`, `VM_CPUS`, `VM_SYS_SIZE`, `VM_DATA_SIZE` and `VM_DISPLAY`. Guest SSH is forwarded to `localhost:2222`. Anything after `--` goes straight to QEMU.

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
- [x] Storage settings schema (`system.storage`, `system.hostId`)
- [x] Storage component: mount `system.storage` devices, import ZFS pools, make media apps wait for their disks
- [x] Installer: write `settings.nix` storage lines for media / downloads disks
- [ ] Finish the nginx, SMB, NFS, Docker and sandbox VM components
- [ ] Hardware support for aarch64 boards
