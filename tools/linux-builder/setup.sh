#!/bin/bash
# Installs or removes the Linux builder VM (flake output linux-builder). Run with sudo:
#   sudo ./setup.sh install
#   sudo ./setup.sh uninstall
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
nix=/nix/var/nix/profiles/default/bin/nix
state=/var/lib/linux-builder
key=$state/keys/builder_ed25519
label=org.nixos.linux-builder
plist=/Library/LaunchDaemons/$label.plist
ssh_conf=/etc/ssh/ssh_config.d/100-linux-builder.conf
nix_conf=/etc/nix/nix.custom.conf
det_conf=/etc/determinate/config.json
# Public host key of the nixpkgs builder VM, base64 encoded (from the nixpkgs manual).
host_key=c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUpCV2N4Yi9CbGFxdDFhdU90RStGOFFVV3JVb3RpQzVxQkorVXVFV2RWQ2Igcm9vdEBuaXhvcwo=

[ "$(id -u)" -eq 0 ] || { echo "run this with sudo" >&2; exit 1; }

# Determinate's own builder must be off, or it can still take Linux builds.
set_determinate_builder() { # enabled | disabled
  [ -f "$det_conf" ] || { mkdir -p "$(dirname "$det_conf")"; echo '{"builder":{}}' > "$det_conf"; }
  plutil -replace builder.state -string "$1" "$det_conf"
}

remove_nix_block() {
  [ ! -f "$nix_conf" ] || sed -i '' '/^# BEGIN linux-builder$/,/^# END linux-builder$/d' "$nix_conf"
}

case "${1:-}" in
install)
  install -d -m 700 "$state" "$state/keys"
  [ -f "$key" ] || ssh-keygen -q -t ed25519 -N "" -C builder@localhost -f "$key"

  # Evaluate the flake as the repo's owner: git refuses repos owned by another user.
  runner="$(sudo -H -u "${SUDO_USER:-root}" "$nix" build --no-link --print-out-paths "$repo#linux-builder.run-builder")"
  HOME=/var/root "$nix" build --out-link "$state/runner" "$runner"

  cat > "$ssh_conf" <<EOF
Host linux-builder
  Hostname localhost
  HostKeyAlias linux-builder
  Port 31022
  User builder
  IdentityFile $key
EOF

  # run-builder reads the public key from ./keys.
  cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/sh</string><string>-c</string>
    <string>/bin/wait4path /nix/store &amp;&amp; exec $state/runner/bin/run-builder</string>
  </array>
  <key>WorkingDirectory</key><string>$state</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>NIX_REMOTE</key><string>daemon</string>
    <key>NIX_SSL_CERT_FILE</key><string>/etc/nix/macos-keychain.crt</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/var/log/linux-builder.log</string>
  <key>StandardErrorPath</key><string>/var/log/linux-builder.log</string>
</dict>
</plist>
EOF
  launchctl bootout "system/$label" 2>/dev/null || true
  launchctl bootstrap system "$plist"

  remove_nix_block
  cat >> "$nix_conf" <<EOF
# BEGIN linux-builder
builders = ssh-ng://builder@linux-builder aarch64-linux,x86_64-linux $key 3 1 benchmark,big-parallel,nixos-test - $host_key
builders-use-substitutes = true
# END linux-builder
EOF
  set_determinate_builder disabled
  launchctl kickstart -k system/systems.determinate.nix-daemon
  echo "Installed. The VM starts on the first Linux build and stops after 10 idle minutes."
  ;;
uninstall)
  launchctl bootout "system/$label" 2>/dev/null || true
  rm -f "$plist" "$ssh_conf"
  remove_nix_block
  set_determinate_builder enabled
  launchctl kickstart -k system/systems.determinate.nix-daemon
  echo "Removed. The VM's disk and key are still in $state; delete it to free the space."
  ;;
*)
  echo "usage: sudo $0 install|uninstall" >&2
  exit 1
  ;;
esac
