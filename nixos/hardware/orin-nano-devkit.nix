{ config, pkgs, ... }:

let
  rtw88 = "lib/firmware/rtw88";
in
{
  hardware.nvidia-jetpack = {
    som = "orin-nano";
    carrierBoard = "devkit";
    super = true;

    # IMX219 on CAM0 and CAM1; an empty connector just fails to probe.
    # Applied by UEFI: changing it needs a capsule update.
    flashScriptOverrides.additionalDtbOverlays = [
      "${config.hardware.deviceTree.dtbSource}/tegra234-p3767-camera-p3768-imx219-dual.dtbo"
    ];
  };

  # Firmware for Linux's driver for the devkit's Realtek Wi-Fi card (rtw88_8822ce)
  hardware.firmware = [
    (pkgs.runCommand "rtw8822c-firmware" { } ''
      install -Dm0444 -t $out/${rtw88} \
        ${pkgs.linux-firmware}/${rtw88}/rtw8822c_fw.bin \
        ${pkgs.linux-firmware}/${rtw88}/rtw8822c_wow_fw.bin
    '')
  ];

  networking.networkmanager.ensureProfiles.profiles = {
    home-wifi.connection.interface-name = "wlP1p1s0"; # Wi-Fi card (PCIe domain 1)
    ethernet.connection.interface-name = "enP8p1s0"; # Built-in Ethernet port (PCIe domain 8)
  };
}
