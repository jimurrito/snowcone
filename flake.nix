{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix.url = "github:ryantm/agenix";
    test-vm = {
      url = "github:jimurrito/nixos-test-vm";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    qkqemunix = {
      url = "github:jimurrito/qkqemunix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  #
  # These are the things that you actually use from the flake.
  # This will include modules that other flakes can use, or system configurations.
  outputs =
    inputs@{
      nixpkgs,
      home-manager,
      nixos-hardware,
      agenix,
      test-vm,
      qkqemunix,
      ...
    }:
    let
      nixosSystem = nixpkgs.lib.nixosSystem;
      lib = nixpkgs.lib;
      # Packages needed on all installations
      commonPkgs = [
        home-manager.nixosModules.home-manager
        agenix.nixosModules.default
      ];
      # CPU drivers
      cpuBundle = [
        nixos-hardware.nixosModules.common-cpu-intel
        nixos-hardware.nixosModules.common-cpu-amd
      ];
      #
      #
      # <Config-builders>
      # Validate settings.nix against options.nix and fill in defaults
      settings =
        (lib.evalModules {
          modules = [
            ./builders/options.nix
            { snowcone = import ./settings.nix; }
          ];
        }).config.snowcone;
      #
      #
      #
      # ~OS-builder~
      systemCfg = settings.system;
      # GPU handler
      gpuModule =
        {
          nvidia = [ ./components/gpu/nvidia.nix ];
          amd = [ ./components/gpu/amd.nix ];
          intel = [ ./components/gpu/intel.nix ];
          none = [ ];
        }
        .${systemCfg.gpu};
      #
      #
      #
      # ~Apps Configurator~
      appsCfg = settings.apps;
      # determines what streaming app will be used
      mediaApp =
        {
          plex = [ ./components/mediaServers/plex.nix ];
          jellyfin = [ ./components/mediaServers/jellyfin.nix ];
          both = [
            ./components/mediaServers/plex.nix
            ./components/mediaServers/jellyfin.nix
          ];
          none = [ ];
        }
        .${appsCfg.mediaApp};
      # app loaders
      appModules = lib.concatLists (
        lib.mapAttrsToList (name: path: lib.optional appsCfg.${name}.enable path) {
          nginx = ./components/apps/nginx.nix;
          smb = ./components/filesharing/smb.nix;
          nfs = ./components/filesharing/nfs.nix;
          sandbox = ./components/virt/sandbox-vm.nix;
          docker = ./components/virt/docker.nix;
        }
      );
      #
      # 
      #
      # ~Config bundles~
      cfgBundle = lib.concatLists [
        commonPkgs
        gpuModule
        mediaApp
        appModules
        [ ./components/common.nix ]
      ];
      #
      #
      # 
      # ~Config formatter~
      mkSnowcone =
        {
          system,
          isARM ? false,
          extraModules ? [ ],
        }:
        nixosSystem {
          inherit system;
          specialArgs = {
            inherit
              inputs
              nixos-hardware
              settings
              isARM
              ;
          };
          modules = cfgBundle ++ extraModules;
        };
    in
    {
      #
      #
      # External access to common modules
      modules = {
        common-hardware-x86_64 = [ ./components/hw-conf.nix ] ++ cpuBundle;
      };
      #
      #
      # Merged system configs
      nixosConfigurations = {
        #
        # Barebones ISO installer
        livecd = nixosSystem {
          system = "x86_64-linux";
          modules = commonPkgs ++ [
            (nixpkgs + "/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix")
            ./installer/...
          ];
        };
        #
        # Standard build
        custom_x86_64 = mkSnowcone {
          system = "x86_64-linux";
          extraModules = cpuBundle ++ [ ./components/hw-conf.nix ];
        };
        #
        # EXPERIMENTAL - DOESNT PROVIDE HW SPECIFIC DRIVERS --- (yet)
        custom_arm64 = mkSnowcone {
          system = "aarch64-linux";
          isARM = true;
          extraModules = [
            (nixpkgs + "/nixos/modules/installer/sd-card/sd-image-aarch64.nix")
            # ~SOC specific drivers~
          ];
        };
        #
      };
    };
}
