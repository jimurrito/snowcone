/*
  Seperate from the mediarr.nix as this service should be used behind a VPN

  NOTE:
  if qbit ever has random booting issues, try and delete the lockfile: /services/qbit/qBittorrent/config/lockfile
  https://github.com/qbittorrent/qBittorrent/issues/24164 { 5.1.4 -> 5.2.0 upgrade causes issues. Resolution is removing lock file}

  Uses port [8080]
*/
{
  appDataDir ? "/var/lib",
  interface ? "mullvad0",
  savePath,
  tempPath,
}:
{ user, ... }:
{
  users.groups.media = { };
  users.users.${user}.extraGroups = [ "media" ];
  #
  services.qbittorrent = {
    enable = true;
    openFirewall = true;
    group = "media";
    torrentingPort = 57386;
    profileDir = "${appDataDir}/qbit";
    serverConfig = {
      LegalNotice.Accepted = true;
      Preferences = {
        General = {
          Locale = "en";
          StatusbarExternalIPDisplayed = true;
        };
        WebUI = {
          Username = "admin";
          # nix run git+https://codeberg.org/feathecutie/qbittorrent_password -- -p "<pwd>"
          Password_PBKDF2 = "4ZhYW0Y7lGx6SVkQSCTLJA==:+CDRgNcDDe2wKmyZYwPULIV1X2BN/hEZCqRZWJoN5uAfCF7azqcVhRm7baKnuS0NOj5IBGUUh1J9knEsJSNSVg==";
          Address = "*";
          UseUPnP = false;
          AuthSubnetWhitelistEnabled = true;
          AuthSubnetWhitelist = "10.0.0.0/0";
        };
        Advanced = {
          RecheckOnCompletion = true;
        };
      };
      BitTorrent = {
        Session = {
          BTProtocol = "Both";
          Interface = interface;
          InterfaceName = interface;
          ExcludedFileNames = "*.rar, *.iso, *.zip, *.bat, *.exe, *.scr,";
          GlobalMaxRatio = "2";
          IgnoreSlowTorrentsForQueueing = true;
          MaxActiveDownloads = "8";
          MaxActiveTorrents = "-1";
          MaxActiveUploads = "-1";
          DefaultSavePath = savePath;
          TempPath = tempPath;
          TempPathEnabled = true;
        };
      };
      AutoRun = {
        enabled = true;
        program = ''chmod -R 777 \"%F\"'';
      };
    };
  };
}
