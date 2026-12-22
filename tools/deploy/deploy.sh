#!/bin/bash
# Builds a mission system from this repo (uncommitted changes included, untracked files
# not), copies it to its board over the local network, and sets it for the next boot.
#   ./tools/deploy/deploy.sh <mission-system>
set -euo pipefail

name="${1:?usage: $0 <mission-system>}"
repo="$(cd "$(dirname "$0")/../.." && pwd)"
conf=~/.ssh/config
fail() { echo "error: $*" >&2; exit 1; }

address="$(nix eval --raw "$repo#nixosConfigurations.$name.config.networking.networkmanager.ensureProfiles.profiles.ethernet.ipv4.address1")"
ip="${address%/*}"
subnet="${ip%.*}" # assumes a /24 network

# Every board has the same address, so host keys are kept by name (HostKeyAlias).
if [ "$(ssh -G "$name" | awk '$1 == "hostname" {print $2}')" != "$ip" ]; then
  ! grep -qiE "^ *Host( .*)? $name( |$)" "$conf" 2>/dev/null ||
    fail "$conf has a Host $name entry that does not point to $ip. Fix or remove it."
  cat >> "$conf" <<EOF

# Added by tools/deploy/deploy.sh
Host $name
  HostName $ip
  User clover
  IdentityFile ~/.ssh/id_ecdsa_sk_clover
  HostKeyAlias $name
  ControlMaster auto
  ControlPath ~/.ssh/control-%C
  ControlPersist 10m
EOF
  echo "Added Host $name to $conf."
fi

# Without an address on the board's network, give a fixed one to the wired port cabled
# straight to the board: not Wi-Fi or Thunderbolt, with a link but no DHCP address. This
# changes that port's settings in System Settings; a LAN connection is left alone.
if ! ifconfig | grep -q "inet $subnet\."; then
  wired="$(networksetup -listallhardwareports |
    awk '/^Hardware Port/ {port = $0} /^Device/ && port !~ /Wi-Fi|Thunderbolt/ {print $2}')"
  direct="$(for dev in $wired; do
    info="$(ifconfig "$dev")"
    if grep -q 'status: active' <<<"$info" && ! grep 'inet ' <<<"$info" | grep -qv 'inet 169\.254\.'; then
      echo "$dev"
    fi
  done)"
  [ "$(grep -c . <<<"$direct")" -eq 1 ] ||
    fail "found $(grep -c . <<<"$direct") Ethernet ports cabled straight to a board, need 1. Or give this
Mac an address on $subnet.0/24 yourself in System Settings > Network."
  service="$(networksetup -listnetworkserviceorder | grep -B1 "Device: $direct)" | sed -n 's/^([0-9*]*) //p')"
  echo "Setting \"$service\" to $subnet.4 (needs your Mac password)."
  sudo networksetup -setmanual "$service" "$subnet.4" 255.255.255.0
fi
ping -c 3 -t 5 -q "$ip" >/dev/null || fail "$ip does not answer. Is the board on and cabled?"
[ "$(ssh "$name" hostname)" = "$name" ] || fail "the board at $ip is not $name"

toplevel="$(nix build --no-link --print-out-paths "$repo#$name-toplevel")"
# Built here, so unsigned; the board accepts it because clover is a trusted Nix user.
nix copy --no-check-sigs --to "ssh-ng://$name" "$toplevel"
# The board's sudo password comes from 1Password on stdin, never on screen or in a variable.
# shellcheck disable=SC2029 # $toplevel is meant to expand here, on the Mac
op read op://clover/sudo-auth/password |
  ssh "$name" "sudo -S -p '' sh -c 'nix-env -p /nix/var/nix/profiles/system --set $toplevel && $toplevel/bin/switch-to-configuration boot'"
echo "Done. To start it now: ssh $name sudo reboot"
