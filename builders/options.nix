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
        mediaDir = mkOption {
          type = types.str;
          default = "/nas";
          description = "Directory where media data will be stored";
        };
        downloadDir = mkOption {
          type = types.str;
          default = "/nas";
          description = "Directory where download media data will be stored";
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
