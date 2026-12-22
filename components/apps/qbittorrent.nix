/*
  Seperate from the mediarr.nix as this service should be used behind a VPN.
  With apps.downloader.wireGuard enabled, wireguard.nix confines this service to the
  VPN namespace; nothing here needs to know about it.

  NOTE:
  if qbit ever has random booting issues, try and delete the lockfile: /services/qbit/qBittorrent/config/lockfile
  https://github.com/qbittorrent/qBittorrent/issues/24164 { 5.1.4 -> 5.2.0 upgrade causes issues. Resolution is removing lock file}

  Uses port [8080]
*/
{ lib, settings, ... }:
let
  user = settings.system.userName;
  qbitCfg = settings.apps.downloader.qBittorrent;
  savePath = settings.system.storage.downloads.path;
in
{
  #
  services.qbittorrent = {
    enable = true;
    openFirewall = true;
    group = "media";
    torrentingPort = qbitCfg.torrentingPort;
    serverConfig = {
      LegalNotice.Accepted = true;
      Preferences = {
        General = {
          Locale = "en";
          StatusbarExternalIPDisplayed = true;
        };
        WebUI = {
          Username = user;
          Password_PBKDF2 = qbitCfg.webUIPassword_PBKDF2;
          Address = "*";
          UseUPnP = false;
          AuthSubnetWhitelistEnabled = qbitCfg.authBypassSubnets != [ ];
          AuthSubnetWhitelist = lib.concatStringsSep ", " qbitCfg.authBypassSubnets;
        };
        Advanced = {
          RecheckOnCompletion = true;
        };
      };
      BitTorrent = {
        Session = {
          BTProtocol = "Both";
          ExcludedFileNames = "*.rar, *.iso, *.zip, *.bat, *.exe, *.scr,";
          GlobalMaxRatio = toString qbitCfg.seedRatio;
          IgnoreSlowTorrentsForQueueing = true;
          MaxActiveDownloads = toString qbitCfg.activeDownloads;
          MaxActiveTorrents = "-1";
          MaxActiveUploads = "-1";
          DefaultSavePath = savePath;
          TempPath = "${savePath}/incomplete";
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
