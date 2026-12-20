{
  lib,
  config,
  modulesPath,
  isARM ? false,
  ...
}:
let
  useSwap = true;
in
{
  #
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];
  #
  # Bootloader config
  boot = {
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
    kernelModules = [ "kvm-amd" ];
    extraModulePackages = [ ];
    initrd = {
      kernelModules = [ ];
      availableKernelModules = [
        "nvme"
        "xhci_pci"
        "ahci"
        "usbhid"
        "usb_storage"
        "sd_mod"
        "sr_mod"
        # Virtual disks (QEMU/libvirt, Proxmox, Unraid VMs, the snowcone test VM).
        # Only loaded when such a controller exists, so harmless on bare metal.
        "virtio_pci"
        "virtio_blk"
        "virtio_scsi"
      ];
    };
  };
  #
  # file systems required to boot
  # NAS file systems will be configured elsewhere
  fileSystems = {
    "/" = {
      device = "/dev/disk/by-label/nixos";
      fsType = "btrfs";
    };
    "/boot" = {
      device = "/dev/disk/by-label/boot";
      fsType = "vfat";
      options = [
        "fmask=0077"
        "dmask=0077"
      ];
    };
  };
  # Swap (ram + video memory + 1GB)
  swapDevices = if useSwap then [ { device = "/dev/disk/by-label/swap"; } ] else [ ];
  #
  # enable nm
  networking.networkmanager.enable = true;
  networking.useDHCP = lib.mkDefault true;
  #
  # CPU Architecture
  nixpkgs.hostPlatform = lib.mkDefault (if isARM then "aarch64-linux" else "x86_64-linux");
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
