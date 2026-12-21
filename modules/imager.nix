{
  missionSystem,
  passwordHashFile,
}:
{
  lib,
  modulesPath,
  pkgs,
  ...
}:

let
  name = missionSystem.config.networking.hostName;
  inherit (missionSystem.config.system.build) toplevel;

  passwordHash =
    pkgs.runCommand "clover-password-hash"
      {
        hashFile =
          if passwordHashFile == "" then
            ""
          else if lib.hasPrefix "/" passwordHashFile then
            builtins.path {
              path = passwordHashFile;
              name = "clover-password-hash-source";
            }
          else
            throw "CLOVER_HASH_FILE must be an absolute path";
      }
      ''
        if [ -z "$hashFile" ]; then
          echo "error: set CLOVER_HASH_FILE and build with --impure. See README.md." >&2
          exit 1
        fi
        if ! grep -qE '^[$]y[$][./A-Za-z0-9$]+$' "$hashFile" || [ "$(wc -l < "$hashFile")" -gt 1 ]; then
          echo "error: CLOVER_HASH_FILE does not contain one yescrypt hash" >&2
          exit 1
        fi
        cp "$hashFile" "$out"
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

      install -d -m 700 -o root -g root /mnt/etc/secrets
      install -m 600 -o root -g root ${passwordHash} /mnt/etc/secrets/clover-password.hash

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

  networking.hostName = "${name}-installer";
  image.baseName = lib.mkForce "${name}-installer";

  isoImage.storeContents = [ toplevel ];
  environment.systemPackages = [ install ];
}
