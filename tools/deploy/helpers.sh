# shellcheck shell=bash
# Sourced by deploy.sh and secrets.sh: parses [-l] <name>, sets $name, $repo and $target, and
# checks the board answers over Wi-Fi, or with -l over the cable.

cable=false
if [ "${1:-}" = -l ]; then cable=true; shift; fi
name="${1:?usage: $0 [-l] <mission-system>}"
shift
repo="$(cd "$(dirname "$0")/../.." && pwd)"
conf=~/.ssh/config
fail() { echo "error: $*" >&2; exit 1; }
config() { nix eval "$repo#nixosConfigurations.$name.config.$1" "${@:2}"; }

# Wi-Fi by default; -l uses the cable and the board's fixed address.
target="$name"
host="$name.local"
if $cable; then
  target="$name-local"
  address="$(config networking.networkmanager.ensureProfiles.profiles.ethernet.ipv4.address1 --raw)"
  host="${address%/*}"
  subnet="${host%.*}" # assumes a /24 network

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
fi

# SSH entry for this route, if missing. Both routes keep the host key under <name>.
if ! grep -qx "Host $target" "$conf" 2>/dev/null; then
  cat >> "$conf" <<EOF

# Added by tools/deploy
Host $target
  HostName $host
  User clover
  IdentityFile ~/.ssh/id_ecdsa_sk_clover
  HostKeyAlias $name
  ControlMaster auto
  ControlPath ~/.ssh/control-%C
  ControlPersist 10m
EOF
  echo "Added Host $target to $conf."
fi

ping -c 3 -t 5 -q "$host" >/dev/null ||
  fail "$host does not answer. Is the board on? Without Wi-Fi, connect a cable and use -l."
[ "$(ssh "$target" hostname)" = "$name" ] || fail "the board at $host is not $name"

# Runs stdin as root on the board. The sudo password goes first on stdin, never on screen.
as_root() {
  { op read op://clover/sudo-auth/password; cat; } | ssh "$target" "sudo -S -p '' sh -es"
}
