{
  pkgs,
  config,
  nixos-hardware,
  ...
}:
{
  imports = [
    nixos-hardware.nixosModules.common-gpu-nvidia
  ];
  #
  #
  # https://github.com/NixOS/nixpkgs/blob/master/doc/languages-frameworks/cuda.section.md#running-docker-or-podman-containers-with-cuda-support-cuda-docker-podman
  #
  # Contains must declare the GPU support as so:
  #   ...
  #   devices:
  #     - driver: cdi
  #       capabilities: [gpu]
  #       device_ids:
  #        - nvidia.com/gpu=all
  #
  #
  nixpkgs.config.allowUnfree = true;
  #
  #
  # Nvidia drivers
  hardware = {
    # Allows unfree software
    enableAllFirmware = true;
    # allow open source drivers. required for GPUs 20-series or newer.
    nvidia = {
      open = false;
      prime.offload.enable = false;
      modesetting.enable = true;
      package = config.boot.kernelPackages.nvidiaPackages.production;
      # hibernates the graphics memory so steamdeck sleep works
      powerManagement.enable = true;
    };
    graphics = {
      enable = true;
      enable32Bit = true;
      extraPackages = with pkgs; [
        vulkan-validation-layers
        vulkan-extension-layer
        vulkan-loader
        vulkan-tools
      ];
    };
  };
}
