#
# NFSv4 server, exports from `settings.apps.nfs.shares`.
#
# Only NFSv4 is served, so the firewall needs TCP 2049 and nothing else.
# Clients mount with e.g. `mount -t nfs4 snowcone:/nas/media /mnt/media`.
#
# NOTE: NFS trusts the client's user IDs. Files written over an `rw` share are owned by the
# client user's UID, so match UIDs (or groups) between machines. Root on the client is
# mapped to `nobody` (root_squash).
#
{ lib, settings, ... }:
let
  nfsCfg = settings.apps.nfs;
  #
  # "/nas/media" 192.168.1.0/24(ro,sync,no_subtree_check) 10.0.0.5(ro,sync,no_subtree_check)
  mkExport =
    share:
    let
      opts = "${share.access},sync,no_subtree_check";
    in
    ''"${share.path}" ''
    + lib.concatMapStringsSep " " (client: "${client}(${opts})") share.allowed;
in
{
  services.nfs = {
    server = {
      enable = true;
      createMountPoints = true;
      exports = lib.concatMapStringsSep "\n" mkExport nfsCfg.shares + "\n";
    };
    # v4 only: no rpcbind/mountd ports to open
    settings.nfsd = {
      vers3 = false;
      vers4 = true;
    };
  };
  #
  networking.firewall.allowedTCPPorts = [ 2049 ];
}
