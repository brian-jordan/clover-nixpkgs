{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (config.clover) secretsDir;
in
{
  imports = [
    ./network.nix
    ./cloudflare.nix
  ];

  options.clover.secretsDir = lib.mkOption {
    type = lib.types.str;
    default = "/etc/secrets";
    readOnly = true;
    description = "Where tools/deploy/secrets.sh writes secrets on the board.";
  };

  config = {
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
      hashedPasswordFile = "${secretsDir}/clover-password.hash";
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
  };
}
