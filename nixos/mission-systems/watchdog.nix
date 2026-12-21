{
  imports = [ ../hardware/orin-nano-devkit.nix ];

  networking.hostName = "watchdog";

  system.stateVersion = "26.11";
}
