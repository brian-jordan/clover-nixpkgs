# Home Wi-Fi, the Ethernet port for cabled deploys, time sync and mDNS. Internet traffic goes
# through WARP (cloudflare.nix).
{ config, ... }:

let
  inherit (config.clover) secretsDir;
in
{
  config = {
    networking.networkmanager.enable = true;

    systemd.services.NetworkManager-ensure-profiles.serviceConfig.EnvironmentFile = [
      "-${secretsDir}/wifi.env"
    ];

    networking.networkmanager.ensureProfiles.profiles.home-wifi = {
      connection = {
        id = "home-wifi";
        type = "wifi";
      };
      wifi = {
        mode = "infrastructure";
        ssid = "$HOME_WIFI_SSID";
      };
      wifi-security = {
        key-mgmt = "wpa-psk";
        psk = "$HOME_WIFI_PASSWORD";
      };
      ipv4.method = "auto";
      ipv6.method = "disabled";
    };

    # Fixed address for deploying over a cable (deploy.sh -l), plus DHCP on a LAN.
    networking.networkmanager.ensureProfiles.profiles.ethernet = {
      connection = {
        id = "ethernet";
        type = "ethernet";
      };
      ipv4 = {
        method = "auto";
        address1 = "192.168.6.2/24";
        dhcp-timeout = 2147483647; # never give up on DHCP, which would drop the fixed address too
      };
      ipv6.method = "disabled";
    };

    # Cloudflare's, by address so the clock can be set before DNS and WARP work.
    networking.timeServers = [
      "162.159.200.1"
      "162.159.200.123"
    ];

    # <hostname>.local on the LAN, for ssh clover@<hostname>.local.
    services.avahi = {
      enable = true;
      settings.publish = {
        disable-publishing = false;
        publish-addresses = true;
      };
    };
  };
}
