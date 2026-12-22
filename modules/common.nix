{ pkgs, ... }:

let
  # Home Wi-Fi router, and Cloudflare's time servers by address because there is no DNS.
  router = "10.0.0.1";
  timeServers = [
    "162.159.200.1"
    "162.159.200.123"
  ];
in
{
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [ "@wheel" ];
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  boot.loader = {
    systemd-boot.enable = true;
    efi.canTouchEfiVariables = true;
  };

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/BOOT";
    fsType = "vfat";
    options = [ "umask=0077" ];
  };

  time.timeZone = "UTC";

  networking.networkmanager.enable = true;

  systemd.services.NetworkManager-ensure-profiles.serviceConfig.EnvironmentFile = [
    "-/etc/secrets/wifi.env"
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

  networking.timeServers = timeServers;

  # <hostname>.local on the LAN, for ssh clover@watchdog.local.
  services.avahi = {
    enable = true;
    publish = {
      enable = true;
      addresses = true;
    };
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  programs.nix-ld.enable = true;

  users.users.clover = {
    isNormalUser = true;
    hashedPasswordFile = "/etc/secrets/clover-password.hash";
    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
    ];
    openssh.authorizedKeys.keys = [
      "sk-ecdsa-sha2-nistp256@openssh.com AAAAInNrLWVjZHNhLXNoYTItbmlzdHAyNTZAb3BlbnNzaC5jb20AAAAIbmlzdHAyNTYAAABBBDMnZyXCiX4C/dEknmqzQ2dNIH/gWIdVutBEOqW54U+dXx+nBcfjYUW6hF2TSrEyfWJJSJdVOqzTvh1LkGrNOwsAAAAEc3NoOg== clover"
    ];
  };

  environment.systemPackages = with pkgs; [
    git
    vim
  ];
}
