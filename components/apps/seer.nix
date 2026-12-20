# Uses port [5055]
# Data goes to [/var/lib/seerr]
{ ... }:
{
  services.seerr = {
    enable = true;
    openFirewall = true;
  };
}
