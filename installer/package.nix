#
# `snowcone-install` — the interactive TTY installer used by the live CD.
#
{
  writeShellApplication,
  gum,
  jq,
  curl,
  git,
  gptfdisk,
  parted,
  dosfstools,
  btrfs-progs,
  e2fsprogs,
  xfsprogs,
  util-linux,
  coreutils,
  gawk,
  networkmanager,
  ntfs3g,
  exfatprogs,
}:
writeShellApplication {
  name = "snowcone-install";
  # nix / nixos-install come from the live system's PATH
  runtimeInputs = [
    gum
    jq
    curl
    git
    gptfdisk # sgdisk
    parted # partprobe
    dosfstools
    btrfs-progs
    e2fsprogs
    xfsprogs
    util-linux
    coreutils
    gawk
    networkmanager # nmtui
    ntfs3g # ntfsfix -n: spot NTFS volumes Windows left dirty
    exfatprogs
  ];
  text = builtins.readFile ./snowcone-install.sh;
}
