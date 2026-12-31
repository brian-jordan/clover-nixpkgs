# Home Wi-Fi with no default route, the Ethernet port for cabled deploys, time sync and mDNS.
{ config, lib, ... }:

let
  inherit (config.clover) router secretsDir;
  # Cloudflare's time servers, by address because there is no DNS.
  timeServers = [
    "162.159.200.1"
    "162.159.200.123"
  ];
in
{
  options.clover.router = lib.mkOption {
    type = lib.types.str;
    default = "10.0.0.1";
    readOnly = true;
    description = "Home Wi-Fi router.";
  };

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
      ipv4 = {
        method = "auto";
        never-default = true; # no default route, so no internet
        ignore-auto-dns = true;
        route1 = "${builtins.elemAt timeServers 0}/32,${router}";
        route2 = "${builtins.elemAt timeServers 1}/32,${router}";
      };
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

    networking.timeServers = timeServers;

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
