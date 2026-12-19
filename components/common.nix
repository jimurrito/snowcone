{
  user ? "user",
  pwd ? "snowcone",
  hostName ? "snowcone",
}:
{ config, pkgs, ... }:
let
  nixosRelease = config.system.nixos.release;
in
{
  #
  # System release version
  system.stateVersion = nixosRelease;
  #
  # System hostname
  networking.hostName = hostName;
  #
  # Nix configs
  nixpkgs.config.allowUnfree = true;
  nix = {
    # nix use config
    settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    # nix garbage collection
    gc = {
      automatic = true;
      dates = "weekly"; # systemd calendar format
      options = "--delete-older-than 30d";
    };
  };
  #
  # Age
  # Set path for age key (used by agenix)
  age.identityPaths = [ "/home/${user}/.ssh/${hostName}" ];
  #
  users.users = {
    # Allows users to change passwords post deployment
    mutableUsers = true;
    # builtin user
    ${user} = {
      isNormalUser = true;
      password = pwd;
      extraGroups = [ "wheel" ];
    };
  };
  #
  # Journal config
  services.journald.settings.Journal = {
    SystemMaxUse = "500M";
    SystemMaxFileSize = "50M";
    SystemMaxFiles = 10;
    MaxRetentionSec = "1month";
    SyncIntervalSec = "5m";
  };
  #
  # Home-manager
  home-manager.users = {
    root.home.stateVersion = nixosRelease;
    ${user}.home.stateVersion = nixosRelease;
  };
  #
  # Installs baseline packages
  environment.systemPackages = with pkgs; [
    jq
    git
    wget
    htop
    btop
    sysstat
    tcpdump
    fastfetch
    tmux
    dig
    ntfs3g
    fuse
    smartmontools
    conceal
    nh
    dix # (for nh)
    cloud-utils
  ];
  #
}
