{ lib, ... }:

{
  hardware.nvidia-jetpack.enable = true;

  hardware.nvidia-jetpack.firmware.autoUpdate = true;

  # jetpack-nixos supplies NVIDIA's L4T GPU drivers through this.
  hardware.graphics.enable = true;

  nixpkgs.hostPlatform = "aarch64-linux";
  # JetPack's NVIDIA drivers and firmware are unfree.
  nixpkgs.config.allowUnfree = true;

  # The installer CD turns this on, which adds initrd modules for PCs, VMs and other
  # ARM boards that NVIDIA's kernel doesn't build. Only matters for the installer.
  hardware.enableAllHardware = lib.mkForce false;
}
