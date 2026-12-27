{ lib, ... }:

{
  hardware.nvidia-jetpack.enable = true;

  hardware.nvidia-jetpack.firmware.autoUpdate = true;

  hardware.graphics.enable = true;

  nixpkgs.hostPlatform = "aarch64-linux";
  nixpkgs.config.allowUnfree = true;

  hardware.enableAllHardware = lib.mkForce false;
  boot.zfs.forceImportRoot = false;
}
