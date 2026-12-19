{ lib, ... }: 
with lib;
{
  # Options for snowcone
  options.services.snowcone = {
    #
    builder = {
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
        type = types.str;
        default = "none";
        description = "GPU used by the server. [nvidia|amd|intel|none]";
      };
      timeZone = mkOption {
        type = types.str;
        default = "America/Los_Angeles";
        description = "Localized timezone";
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
    # 
    apps = {
      mediaApp =  mkOption {
        type = types.str;
        default = "both";
        description = "Media server to be used on the snowcone server";
      };
      nginx = {};
      smb = {};
      nfs = {};
      sandbox = {};
    };
    # 
  };
}
