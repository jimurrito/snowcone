{ pkgs, nixos-hardware, ... }: {
  imports = [
    nixos-hardware.nixosModules.common-gpu-intel
  ];
  #
  hardware.enableRedistributableFirmware = true;
  boot.kernelParams = [ "i915.enable_guc=3" ];
  hardware = {
    graphics = {
      enable = true;
      extraPackages = with pkgs; [
        intel-media-driver # VA-API (iHD) userspace
        vpl-gpu-rt # oneVPL (QSV) runtime
        intel-compute-runtime # OpenCL (NEO) + Level Zero for Arc/Xe
      ];
    };
  };
  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "iHD"; # Prefer the modern iHD backend
  };
  environment.systemPackages = with pkgs; [
    intel-gpu-tools
    brightnessctl
    acpi
  ];
}
