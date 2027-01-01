# shellcheck shell=bash
# Sourced by deploy.sh and secrets.sh: parses [-r|-l] <name>, sets $name, $repo, $target, $mdns,
# $vault and $secrets_dir, and finds a route to the board: Wi-Fi, then its Mesh IP (remote), then
# the cable (local). -r or -l uses only that route.

routes=(wifi remote local)
case "${1:-}" in
-r) routes=(remote); shift ;;
-l) routes=(local); shift ;;
esac
name="${1:?usage: $0 [-r|-l] <mission-system>}"
shift
repo="$(cd "$(dirname "$0")/../.." && pwd)"
conf=~/.ssh/config
fail() { echo "error: $*" >&2; exit 1; }
config() { nix eval "$repo#nixosConfigurations.$name.config.$1" "${@:2}"; }
openssl() { nix run --inputs-from "$repo" nixpkgs#openssl -- "$@"; }
vault=op://clover
# shellcheck disable=SC2034 # used by deploy.sh and secrets.sh
secrets_dir="$(config clover.secretsDir --raw)"
mdns="$name.local"

# The board's Mesh IP from its newest WARP registration, or nothing. Needs cf signed in.
mesh_ip() {
  cf zero-trust devices registrations list -q --search "$name" |
    jq -r --arg name "$name" '[.[] | select(.device.name == $name)] | max_by(.last_seen_at) | .virtual_ipv4 // empty'
}

# Without an address on the board's network, give a fixed one to the wired port cabled
# straight to the board: not Wi-Fi or Thunderbolt, with a link but no DHCP address. This
# changes that port's settings in System Settings; a LAN connection is left alone.
setup_cable() {
  local subnet="${host%.*}" # assumes a /24 network
  ifconfig | grep -q "inet $subnet\." && return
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
}

# Sets $target and $host for a route, and adds or updates its SSH entry. Every route keeps the
# host key under <name>. Fails if the route has no address.
use() {
  case "$1" in
  wifi) target="$name" host="$mdns" ;;
  remote)
    target="$name-remote"
    host="$(mesh_ip)"
    [ -n "$host" ] || return
    ;;
  local)
    target="$name-local"
    host="$(config networking.networkmanager.ensureProfiles.profiles.ethernet.ipv4.address1 --raw)"
    host="${host%/*}"
    setup_cable
    ;;
  esac
  if grep -qx "Host $target" "$conf" 2>/dev/null; then
    # The Mesh IP changes when the board enrolls again.
    sed -i '' "/^Host $target\$/,/^\$/s/^  HostName .*/  HostName $host/" "$conf"
    return
  fi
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
}

for route in "${routes[@]}"; do
  use "$route" || continue
  if seen="$(ssh -o ConnectTimeout=5 "$target" hostname)"; then break; fi
done
[ -n "$seen" ] ||
  fail "$name does not answer over ${routes[*]}. Is the board on? Remote needs cf signed in and the Cloudflare One client connected."
[ "$seen" = "$name" ] || fail "the board at $host is $seen, not $name"
echo "Using $target ($host)."

# Runs stdin as root on the board. The sudo password goes first on stdin, never on screen.
as_root() {
  { op read "$vault/sudo-auth/password"; cat; } | ssh "$target" "sudo -S -p '' sh -es"
}
