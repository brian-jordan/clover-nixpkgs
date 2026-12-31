{
  missionSystem,
  passwordHash,
}:
{
  lib,
  modulesPath,
  pkgs,
  ...
}:

let
  name = missionSystem.config.networking.hostName;
  installerName = "${name}-installer";
  # Where the mission system reads it, under the install target /mnt.
  passwordFile = "/mnt${missionSystem.config.users.users.clover.hashedPasswordFile}";
  inherit (missionSystem.config.system.build) toplevel;

  passwordHashFile =
    pkgs.runCommand "clover-password-hash"
      {
        hash = passwordHash;
      }
      ''
        if [ -z "$hash" ]; then
          echo "error: set CLOVER_HASH and build with --impure. See README.md." >&2
          exit 1
        fi
        if [[ "$hash" == *$'\n'* ]] || ! printf '%s' "$hash" | grep -qxE '[$]y[$][./A-Za-z0-9$]+'; then
          echo "error: CLOVER_HASH is not one yescrypt hash" >&2
          exit 1
        fi
        printf '%s\n' "$hash" > "$out"
      '';

  install = pkgs.writeShellApplication {
    name = "install-mission-system";
    runtimeInputs = [ pkgs.util-linux ];
    text = ''
      if [ "$(id -u)" -ne 0 ]; then
        echo "error: run this with sudo" >&2
        exit 1
      fi
      for dir in /mnt /mnt/boot; do
        if ! mountpoint -q "$dir"; then
          echo "error: nothing is mounted at $dir" >&2
          exit 1
        fi
      done

      install -d -m 700 -o root -g root ${dirOf passwordFile}
      install -m 600 -o root -g root ${passwordHashFile} ${passwordFile}

      # Root gets no password. The clover user has sudo.
      nixos-install --no-root-passwd --system ${toplevel}
      echo "Installed ${name}. Reboot, and remove the USB drive as the device restarts."
    '';
  };
in
{
  imports = [
    "${modulesPath}/installer/cd-dvd/installation-cd-minimal.nix"
  ];

  networking.hostName = installerName;
  image.baseName = lib.mkForce installerName;

  isoImage.storeContents = [ toplevel ];
  environment.systemPackages = [ install ];
}
