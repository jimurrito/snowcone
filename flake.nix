{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    /*
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    */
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
      self,
      nixpkgs,
      home-manager,
      nixos-hardware,
      agenix,
      ...
    }:
    let
      # Builds a snowcone system from a settings attrset (see builders/mkSnowcone.nix)
      mkSnowcone = import ./builders/mkSnowcone.nix { inherit inputs; };
    in
    {
      #
      # ~Public API for fleet repos~
      lib.mkSnowcone = mkSnowcone;
      #
      # Reusable modules for host configs
      nixosModules = {
        hardware-x86_64 = {
          imports = [
            ./components/hw-conf.nix
            nixos-hardware.nixosModules.common-cpu-intel
            nixos-hardware.nixosModules.common-cpu-amd
          ];
        };
      };
      #
      # `nix flake init -t github:jimurrito/snowcone`
      templates.default = {
        path = ./template;
        description = "Snowcone machine config (settings.nix + hardware.nix)";
      };
      #
      # ~Builds of this repo, for testing~
      nixosConfigurations = {
        #
        # Live CD with the interactive snowcone installer
        # Build: nix build .#nixosConfigurations.livecd.config.system.build.isoImage
        livecd = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          modules = [
            #home-manager.nixosModules.home-manager
            agenix.nixosModules.default
            (nixpkgs + "/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix")
            ./installer
          ];
        };
        #
        # Standard build
        custom_x86_64 = mkSnowcone {
          system = "x86_64-linux";
          settings = import ./examples/settings.nix;
          extraModules = [ self.nixosModules.hardware-x86_64 ];
        };
        #
        # EXPERIMENTAL - DOESNT PROVIDE HW SPECIFIC DRIVERS --- (yet)
        custom_arm64 = mkSnowcone {
          system = "aarch64-linux";
          settings = import ./examples/settings.nix;
          extraModules = [
            (nixpkgs + "/nixos/modules/installer/sd-card/sd-image-aarch64.nix")
            # ~SOC specific drivers~
          ];
        };
        #
      };
    };
}
