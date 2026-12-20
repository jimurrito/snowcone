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
              type = types.str;
              default = "github:/jimurrito/snowcone#custom_x86_64";
              description = "Repo that hosts this machine's configuration.";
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
          description = "Media server to be used on the snowcone server";
        };
        nginx = mkOption {
          description = "Nginix config";
          type = mkSubmod {
            enable = mkEnableOption "Nginx";
          };
        };
        smb = mkOption {
          description = "smb config";
          type = mkSubmod {
            enable = mkEnableOption "smb";
          };
        };
        nfs = mkOption {
          description = "nfs config";
          type = mkSubmod {
            enable = mkEnableOption "nfs";
          };
        };
        sandbox = mkOption {
          description = "sandbox vm config";
          type = mkSubmod {
            enable = mkEnableOption "sandbox vm";
          };
        };
        docker = mkOption {
          description = "docker config";
          type = mkSubmod {
            enable = mkEnableOption "docker";
          };
        };
      };
    };
    #
  };
}
