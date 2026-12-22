{ pkgs, ... }:
{
  hardware.nvidia-jetpack = {
    som = "orin-nano";
    carrierBoard = "devkit";
    super = true;
  };

  # Firmware for Linux's driver for the devkit's Realtek Wi-Fi card (rtw88_8822ce)
  hardware.firmware = [
    (pkgs.runCommand "rtw8822c-firmware" { } ''
      install -Dm0444 -t $out/lib/firmware/rtw88 \
        ${pkgs.linux-firmware}/lib/firmware/rtw88/rtw8822c_fw.bin \
        ${pkgs.linux-firmware}/lib/firmware/rtw88/rtw8822c_wow_fw.bin
    '')
  ];

  networking.networkmanager.ensureProfiles.profiles.ethernet = {
    connection = {
      id = "ethernet";
      type = "ethernet";
      interface-name = "enP8p1s0"; # Built-in Ethernet port (PCIe domain 8)
    };
    ipv4 = {
      method = "auto";
      address1 = "192.168.6.2/24";
      dhcp-timeout = 2147483647; # never give up on DHCP, which would drop the fixed address too
    };
    ipv6.method = "disabled";
  };
}
