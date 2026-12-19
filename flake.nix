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
      # aliases
      nixosSystem = nixpkgs.lib.nixosSystem;
      common-pkgs = [
        home-manager.nixosModules.home-manager
        agenix.nixosModules.default
        ./builders/options.nix
        ./builders/config.nix
      ];
      # CPU drivers
      cpu-bundle = [
        nixos-hardware.nixosModules.common-cpu-intel
        nixos-hardware.nixosModules.common-cpu-amd
      ];
      #
    in
    {
      #
      # Merged system configs
      nixosConfigurations = {
        #
        #
        # Barebones ISO installer
        livecd = nixosSystem {
          system = "x86_64-linux";
          modules = common-pkgs ++ [
            (nixpkgs + "/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix")
            ./installer/...
          ];
        };
        #
        #
        # Builds
        custom_x86_64 = nixosSystem {
          system = "x86_64-linux";
          specialArgs = {
            inherit inputs;
            isARM = false;
          };
          modules =
            common-pkgs
            ++ cpu-bundle
            ++ [
              # GPU drivers
              nixos-hardware.nixosModules.common-gpu-intel
              nixos-hardware.nixosModules.common-gpu-amd
              nixos-hardware.nixosModules.common-gpu-nvidia
              #
              ./CONFIG.nix
            ];
        };
        #
        # EXPERIMENTAL - DOESNT PROVIDE HW SPECIFIC DRIVERS
        custom_arm64 = nixosSystem {
          system = "aarch64-linux";
          specialArgs = {
            inherit inputs;
            isARM = true;
          };
          modules = common-pkgs ++ [
            (nixpkgs + "/nixos/modules/installer/sd-card/sd-image-aarch64.nix") # sd card image
            #
            ./CONFIG.nix
          ];
        };
        #
        #
        #
      };
    };
}
