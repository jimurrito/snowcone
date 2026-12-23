{
  config,
  settings,
  pkgs,
  ...
}:
let
  nixosRelease = config.system.nixos.release;
  user = settings.system.userName;
  pwd = settings.system.userPwd;
  hostName = settings.system.hostName;
  autoUpgrade = settings.system.autoUpgrade;
  ssh = settings.system.ssh;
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
  #  Auto upgrade
  assertions = [
    {
      assertion = autoUpgrade.enable -> autoUpgrade.repo != null;
      message = ''snowcone: autoUpgrade.enable needs autoUpgrade.repo, the flake holding this machine's config (e.g. "github:you/snowcone-fleet#${hostName}").'';
    }
  ];
  system.autoUpgrade = {
    enable = autoUpgrade.enable;
    dates = "daily";
    flake = autoUpgrade.repo;
    fixedRandomDelay = true;
    allowReboot = autoUpgrade.autoReboot;
    rebootWindow = {
      lower = "01:00";
      upper = "05:00";
    };
  };
  #
  # Age - Set path for age key (used by agenix)
  age.identityPaths = [ "/home/${user}/.ssh/${hostName}" ];
  #
  # Allows users to change passwords post deployment
  users.mutableUsers = true;
  users.groups.media = { };
  users.users = {
    # builtin user
    ${user} = {
      isNormalUser = true;
      password = pwd;
      openssh.authorizedKeys.keys = ssh.authorizedKeys;
      extraGroups = [
        "wheel"
        "media"
      ];
    };
  };
  #
  # SSH: only the built-in user, never root. Password login works until keys are set,
  # so a fresh machine is reachable; with the default password, set keys or run `passwd`.
  services.openssh = {
    enable = ssh.enable;
    openFirewall = true;
    settings = {
      PermitRootLogin = "no";
      AllowUsers = [ user ];
      PasswordAuthentication = ssh.authorizedKeys == [ ];
      KbdInteractiveAuthentication = false;
    };
  };
  #
  # Set user timezone
  time.timeZone = settings.system.timeZone;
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
