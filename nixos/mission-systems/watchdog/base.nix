{ config, ... }:
{
  imports = [
    ../../hardware/orin-nano-devkit.nix
    ../../cloudflare.nix
  ];

  networking.hostName = "watchdog";

  # One IMX219 with a 160° lens
  services.camerad = {
    enable = true;
    width = 1640;
    height = 1232;
    frameRate = 30;
    namespace = "watchdog";
  };

  services.streamd = {
    enable = true;
    additionalAddresses = [ config.cloudflare.tunnelAddress ];
  };

  system.stateVersion = "26.11";
}
