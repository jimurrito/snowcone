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
  iproute2,
  openssh,
  age,
  qrencode,
  lib,
  # Live CD root password, shown on the welcome screen as an SSH hint (null: no hint)
  liveRootPassword ? null,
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
    iproute2 # ip: addresses for the SSH hint
    openssh # ssh-keygen: the agenix key for the new machine
    age # test-decrypt the config's secrets with that key
    qrencode # show the public key as a QR code on the console
  ];
  runtimeEnv = lib.optionalAttrs (liveRootPassword != null) {
    SNOWCONE_LIVE_ROOT_PASSWORD = liveRootPassword;
  };
  text = builtins.readFile ./snowcone-install.sh;
}
