{ config, ... }:
{
  imports = [
    ../../hardware/orin-nano-devkit.nix
  ];

  # One IMX219 with a 160° lens
  services.camerad = {
    enable = true;
    width = 1640;
    height = 1232;
    frameRate = 30;
  };

  services.streamd = {
    enable = true;
    inherit (config.clover) secretsDir;
    # Viewers use the home Wi-Fi or the Mesh.
    connectionInterfaces = [
      config.networking.networkmanager.ensureProfiles.profiles.home-wifi.connection.interface-name
      config.cloudflare.warpInterface
    ];
  };

  system.stateVersion = "26.11";
}
