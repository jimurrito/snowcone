{
  pkgs,
  lib,
  ...
}:
with lib;
let
  #
  # makes filesystem bind
  mkFSBind = mnt: dev: {
    ${mnt} = {
      device = dev;
      fsType = "none";
      options = [ "bind" ];
    };
  };
  #
  # NFS Mounts
  mkNFSMounts = [
    "/nfs/iso *(ro,sync,no_subtree_check)"
    "/nfs/media *(ro,sync,no_subtree_check)"
    "/nfs/backup/router 10.1.1.1(rw,sync,no_subtree_check)"
    "/nfs/backup/luna 10.4.18.3(rw,sync,no_subtree_check)"
  ];
in
{
  #
  # NFS Server config
  services.nfs.server = {
    enable = true;
    createMountPoints = true;
    exports = join "\n" mkNFSMounts;
  };
  #
  # Firewall ports
  networking.firewall.allowedTCPPorts = [ 2049 ];
  #
  #  NFS maps
  fileSystems =
    mkFSBind "/nfs/backup" "/disks/raid/backup"
    // mkFSBind "/nfs/media" "/disks/raid/media"
    // mkFSBind "/nfs/iso" "/disks/raid/storage/iso";
  #
  # Ensures mounts are set on rebuild
  system.activationScripts.nfs-exportfs.text = ''
    mount -a
    ${getExe' pkgs.nfs-utils "exportfs"} -av
  '';
  #
}
