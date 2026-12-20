#
# Media & download storage, from `settings.system.storage`.
#
#  - device = null  -> the path is a plain folder on whatever filesystem holds it
#  - device = {...} -> mounted at the path, with per-filesystem options
#
# Mounts use `nofail` so a missing/dirty data disk never blocks boot (SSH stays reachable);
# media apps get `RequiresMountsFor` instead, so they refuse to start rather than writing
# into an empty mount point on the root disk.
#
{
  config,
  lib,
  pkgs,
  settings,
  ...
}:
let
  inherit (lib)
    any
    filter
    mkDefault
    mkIf
    optional
    optionals
    ;
  storage = settings.system.storage;
  user = settings.system.userName;
  #
  # Fixed IDs, only enforced when an ntfs/exfat disk needs numeric uid=/gid= mount options
  mediaUid = 1000;
  mediaGid = 2000;
  #
  paths = [
    storage.media
    storage.downloads
  ];
  mounted = filter (p: p.device != null) paths;
  uses = fs: any (p: p.device.fsType == fs) mounted;
  usesZfs = uses "zfs";
  noPosix = uses "ntfs" || uses "exfat";
  # Is this path on (or inside) an ntfs/exfat mount? Those can't take chown/chmod.
  onNoPosix =
    path:
    any (
      m:
      builtins.elem m.device.fsType [
        "ntfs"
        "exfat"
      ]
      && (path == m.path || lib.hasPrefix "${m.path}/" path)
    ) mounted;
  #
  # ntfs/exfat have no Linux ownership: present everything as user:media, group-writable
  ownerOpts = [
    "uid=${toString mediaUid}"
    "gid=${toString mediaGid}"
    "dmask=002"
    "fmask=113"
  ];
  fsOptions = {
    btrfs = [ "noatime" ];
    xfs = [ "noatime" ];
    ext4 = [ "noatime" ];
    zfs = [ ]; # legacy-mounted dataset; atime is a zfs property
    ntfs = ownerOpts ++ [
      "windows_names" # keep file names valid if the disk goes back to Windows
      "noatime"
    ];
    exfat = ownerOpts ++ [ "noatime" ];
  };
  # "ntfs" in settings means the in-kernel ntfs3 driver
  kernelFsType = fs: if fs == "ntfs" then "ntfs3" else fs;
  #
  mkMount = p: {
    name = p.path;
    value = {
      device = p.device.source;
      fsType = kernelFsType p.device.fsType;
      options = fsOptions.${p.device.fsType} ++ [ "nofail" ];
    };
  };
  #
  # Services that read/write media or downloads, keyed by their NixOS service option
  mediaServices = filter (s: config.services.${s}.enable or false) [
    "plex"
    "jellyfin"
    "sonarr"
    "radarr"
    "lidarr"
    "qbittorrent"
  ];
  storagePaths = map (p: p.path) paths;
in
{
  assertions = [
    {
      assertion = usesZfs -> settings.system.hostId != null;
      message = "snowcone: system.storage uses zfs, so system.hostId must be set to 8 hex chars. Generate one with snowcone's scripts/gen-hostid.sh, or: head -c4 /dev/urandom | od -An -tx1 | tr -d ' '";
    }
    {
      assertion = storage.media.path != storage.downloads.path || storage.downloads.device == null;
      message = "snowcone: system.storage.downloads has its own device but shares its path with media; give downloads a different path (e.g. /cache).";
    }
  ];

  fileSystems = builtins.listToAttrs (map mkMount mounted);

  # Folders for both paths (on the data disk once mounted, or on root without a device).
  # Skipped for ntfs/exfat roots, whose ownership comes from the mount options.
  users.groups.media.gid = mkIf noPosix (mkDefault mediaGid);
  users.users.${user}.uid = mkIf noPosix (mkDefault mediaUid);
  systemd.tmpfiles.rules = map (p: "d ${p.path} 2775 ${user} media - -") (
    filter (p: !onNoPosix p.path) paths
  );

  # Media apps wait for their storage instead of filling the root disk when a disk is missing
  systemd.services = lib.genAttrs mediaServices (_: {
    unitConfig.RequiresMountsFor = storagePaths;
  });

  # ZFS: pools named in fileSystems are imported at boot
  boot.supportedFilesystems = optional usesZfs "zfs";
  networking.hostId = mkIf (settings.system.hostId != null) settings.system.hostId;

  # Repair tools for adopted disks
  environment.systemPackages =
    optionals (uses "ntfs") [ pkgs.ntfs3g ] # ntfsfix: clears the "dirty" flag Windows leaves behind
    ++ optionals (uses "exfat") [ pkgs.exfatprogs ];
}
