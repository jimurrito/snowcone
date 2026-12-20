{ pkgs, nixos-hardware, ... }: {
  imports = [
    nixos-hardware.nixosModules.common-gpu-amd
  ];
  #
  boot.initrd.kernelModules = [ "amdgpu" ];
  # allows GPU drivers to load early
  hardware.amdgpu.initrd.enable = true;
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      vulkan-validation-layers
      vulkan-extension-layer
      vulkan-loader
      vulkan-tools
    ];
  };
  environment.systemPackages = with pkgs; [
    amdgpu_top
    radeontop
  ];
}
