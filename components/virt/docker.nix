#
# Docker daemon + CLI, with the built-in user in the docker group.
# Unused Docker resources are pruned on a schedule (apps.docker.autoPrune).
#
# NOTE: membership in the docker group is root-equivalent.
#
{
  lib,
  settings,
  ...
}:
let
  dockerCfg = settings.apps.docker;
  user = settings.system.userName;
in
{
  virtualisation.docker = {
    enable = true;
    #
    # `docker system prune -f`: stopped containers, unused networks, dangling images
    # and dangling build cache. Volumes are never touched.
    autoPrune = {
      inherit (dockerCfg.autoPrune) enable dates;
      randomizedDelaySec = "1h";
    };
    #
    daemon.settings = {
      # Keep container logs from filling the disk
      log-driver = "json-file";
      log-opts = {
        max-size = "10m";
        max-file = "3";
      };
    }
    // lib.optionalAttrs (dockerCfg.registryMirrors != [ ]) {
      registry-mirrors = dockerCfg.registryMirrors;
    }
    // lib.optionalAttrs (dockerCfg.insecureRegistries != [ ]) {
      insecure-registries = dockerCfg.insecureRegistries;
    };
  };
  #
  users.users.${user}.extraGroups = [ "docker" ];
  #
  # Nvidia GPUs in containers via CDI (see components/gpu/nvidia.nix for the compose syntax)
  hardware.nvidia-container-toolkit.enable = settings.system.gpu == "nvidia";
}
