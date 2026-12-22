{
  hardware.nvidia-jetpack = {
    som = "orin-nano";
    carrierBoard = "devkit";
    super = true;
  };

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
