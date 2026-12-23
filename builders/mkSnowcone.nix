#
# Builds a snowcone NixOS system from a settings attrset.
# Exported as `snowcone.lib.mkSnowcone`.
#
{ inputs }:
{
  system,
  settings, # attrset, e.g. `import ./settings.nix`
  extraModules ? [ ], # host-specific modules (hardware.nix, etc.)
}:
let
  inherit (inputs)
    nixpkgs
    agenix
    nixos-hardware
    ;
  lib = nixpkgs.lib;
  isARM = lib.hasPrefix "aarch64" system;
  #
  # Validate settings against options.nix and fill in defaults
  cfg =
    (lib.evalModules {
      modules = [
        ./options.nix
        {
          _file = "settings.nix"; # nicer error messages
          snowcone = settings;
        }
      ];
    }).config.snowcone;
  #
  # GPU handler
  gpuModule =
    {
      nvidia = [ ../components/gpu/nvidia.nix ];
      amd = [ ../components/gpu/amd.nix ];
      intel = [ ../components/gpu/intel.nix ];
      none = [ ];
    }
    .${cfg.system.gpu};
  #
  # Media server
  mediaApp =
    {
      plex = [ ../components/mediaServers/plex.nix ];
      jellyfin = [ ../components/mediaServers/jellyfin.nix ];
      both = [
        ../components/mediaServers/plex.nix
        ../components/mediaServers/jellyfin.nix
      ];
      none = [ ];
    }
    .${cfg.apps.mediaApp};
  #
  # Optional apps
  appModules = lib.concatLists (
    lib.mapAttrsToList (name: path: lib.optional cfg.apps.${name}.enable path) {
      nginx = ../components/apps/nginx.nix;
      smb = ../components/filesharing/smb.nix;
      nfs = ../components/filesharing/nfs.nix;
      sandbox = ../components/virt/sandbox-vm.nix;
      docker = ../components/virt/docker.nix;
      adguard = ../components/apps/adguard.nix;
    }
  );
  #
  # Downloader: qBittorrent, optionally confined to a WireGuard namespace
  downloader = cfg.apps.downloader;
  downloaderModules =
    lib.optional downloader.qBittorrent.enable ../components/apps/qbittorrent.nix
    ++ lib.optionals downloader.wireGuard.enable [
      inputs.vpn-confinement.nixosModules.default
      ../components/apps/wireguard.nix
    ];
  #
  # Sonarr/Radarr/Lidarr/Seerr/Prowlarr/Flaresolverr
  trackerModules = lib.optional cfg.apps.trackers ../components/apps/mediarr.nix;
in
lib.nixosSystem {
  inherit system;
  specialArgs = {
    inherit inputs nixos-hardware isARM;
    settings = cfg; # modules get the validated, defaulted settings
  };
  modules = lib.concatLists [
    [
      agenix.nixosModules.default
      ../components/common.nix
      ../components/shell.nix
      ../components/storage.nix
    ]
    gpuModule
    mediaApp
    appModules
    downloaderModules
    trackerModules
    extraModules
  ];
}
