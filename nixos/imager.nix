{
  missionSystem,
  passwordHash,
  wifiSsid,
  wifiPassword,
  viewerHash,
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

  wifiEnvFile =
    pkgs.runCommand "clover-wifi-env"
      {
        ssid = wifiSsid;
        password = wifiPassword;
      }
      ''
        if [ -z "$ssid" ] || [ -z "$password" ]; then
          echo "error: set CLOVER_WIFI_SSID and CLOVER_WIFI_PASSWORD. See README.md." >&2
          exit 1
        fi
        if [[ "$ssid$password" == *[\'\\]* || "$ssid$password" == *$'\n'* ]]; then
          echo "error: the Wi-Fi name or password contains ' or \\ or a line break" >&2
          exit 1
        fi
        if [ "''${#password}" -lt 8 ] || [ "''${#password}" -gt 63 ]; then
          echo "error: CLOVER_WIFI_PASSWORD must be 8 to 63 characters" >&2
          exit 1
        fi
        printf "HOME_WIFI_SSID='%s'\nHOME_WIFI_PASSWORD='%s'\n" "$ssid" "$password" > "$out"
      '';

  mediamtxEnvFile =
    pkgs.runCommand "clover-mediamtx-env"
      {
        hash = viewerHash;
      }
      ''
        if [[ "$hash" != argon2:* || "$hash" == *[\'$'\n']* ]]; then
          echo "error: set CLOVER_VIEWER_HASH to one argon2 hash. See README.md." >&2
          exit 1
        fi
        printf "MTX_AUTHINTERNALUSERS_1_PASS='%s'\n" "$hash" > "$out"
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
      install -m 600 -o root -g root ${passwordHashFile} /mnt/etc/secrets/clover-password.hash
      install -m 600 -o root -g root ${wifiEnvFile} /mnt/etc/secrets/wifi.env
      install -m 600 -o root -g root ${mediamtxEnvFile} /mnt/etc/secrets/mediamtx.env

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
