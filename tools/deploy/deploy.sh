#!/bin/bash
# Builds a mission system from this repo (uncommitted changes included, untracked files
# not), copies it and its secrets to its board, and sets it for the next boot. Connects over
# Wi-Fi to <name>.local, or with -l over an Ethernet cable to the board's fixed address.
#   ./tools/deploy/deploy.sh [-l] <mission-system>
set -euo pipefail

cable=false
if [ "${1:-}" = -l ]; then cable=true; shift; fi
name="${1:?usage: $0 [-l] <mission-system>}"
repo="$(cd "$(dirname "$0")/../.." && pwd)"
conf=~/.ssh/config
fail() { echo "error: $*" >&2; exit 1; }

# Wi-Fi by default; -l uses the cable and the board's fixed address.
target="$name"
host="$name.local"
if $cable; then
  target="$name-local"
  address="$(nix eval --raw "$repo#nixosConfigurations.$name.config.networking.networkmanager.ensureProfiles.profiles.ethernet.ipv4.address1")"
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

# Added by tools/deploy/deploy.sh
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

toplevel="$(nix build --no-link --print-out-paths "$repo#$name-toplevel")"
# MediaMTX certificate from clover/stream-ca. Apple requires <= 825 days and serverAuth.
openssl() { nix run --inputs-from "$repo" nixpkgs#openssl -- "$@"; }
ca_key="$(op read op://clover/stream-ca/key | base64 --decode)"
ca_crt="$(op read op://clover/stream-ca/cert | base64 --decode)"
key="$(openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256)"
crt="$(openssl req -x509 -key <(echo "$key") -CA <(echo "$ca_crt") -CAkey <(echo "$ca_key") \
  -days 800 -subj "/CN=$name.local" -addext "basicConstraints=critical,CA:FALSE" \
  -addext "keyUsage=critical,digitalSignature" -addext "extendedKeyUsage=serverAuth" \
  -addext "subjectAltName=DNS:$name.local")" ||
  fail "could not issue a certificate from clover/stream-ca"

# Cloudflare Tunnel token, for systems that have a tunnel (watchdog/tunnel.nix).
tunnel_token=
has_tunnel="$(nix eval "$repo#nixosConfigurations.$name.config.systemd.services" --apply 's: s ? cloudflared')"
if $has_tunnel; then
  tunnel_token="$(op read "op://clover/clover-tunnel/password")" || fail "no token in clover/clover-tunnel"
  # base64 of JSON with an account (a), tunnel (t) and secret (s)
  json="$(base64 --decode <<<"$tunnel_token" 2>/dev/null || true)"
  [[ "$tunnel_token" != *$'\n'* && "$json" == '{'*'"a":'* && "$json" == *'"t":'* && "$json" == *'"s":'* ]] ||
    fail "clover/clover-tunnel does not hold a tunnel token (it starts with eyJ)"
fi

# Built here, so unsigned; the board accepts it because clover is a trusted Nix user.
nix copy --no-check-sigs --to "ssh-ng://$target" "$toplevel"
# On stdin, never on screen: the sudo password, then the script.
{
  op read op://clover/sudo-auth/password
  cat <<EOF
set -eu
(
umask 077
cat > /etc/secrets/mediamtx.key <<'END'
$key
END
cat > /etc/secrets/mediamtx.crt <<'END'
$crt
END
if [ -n "$tunnel_token" ]; then
cat > /etc/secrets/cloudflared.token <<'END'
$tunnel_token
END
fi
)
nix-env -p /nix/var/nix/profiles/system --set $toplevel
$toplevel/bin/switch-to-configuration boot
EOF
} | ssh "$target" "sudo -S -p '' sh -s"
echo "Done. To start it now: ssh $target sudo reboot"
