#!/bin/bash
# Writes secrets from 1Password to the board and restarts what uses them. Default: all the
# system uses. A new board has no Wi-Fi yet: use -l.
#   ./tools/deploy/secrets.sh [-l] <mission-system> [wifi|viewer|cert|tunnel ...]
set -euo pipefail
# shellcheck source=helpers.sh
source "$(dirname "$0")/helpers.sh"

streamd="$(config services.streamd.enable)"
tunnel="$(config systemd.services --apply 's: s ? cloudflared')"
secrets=("$@")
if [ $# -eq 0 ]; then
  secrets=(wifi)
  if $streamd; then secrets+=(viewer cert); fi
  if $tunnel; then secrets+=(tunnel); fi
fi

script="umask 077"
put() { script+=$'\n'"cat > /etc/secrets/$1 <<'END'"$'\n'"$2"$'\n'"END"; }
restart=()
for secret in "${secrets[@]}"; do
  case "$secret" in
  wifi)
    ssid="$(op read op://clover/home-wifi/ssid)"
    password="$(op read op://clover/home-wifi/password)"
    [[ "$ssid$password" != *\'* ]] || fail "the Wi-Fi name or password contains '"
    put wifi.env "HOME_WIFI_SSID='$ssid'"$'\n'"HOME_WIFI_PASSWORD='$password'"
    ;;
  viewer)
    hash="$(op read op://clover/stream-viewer/hash)"
    put mediamtx.env "MTX_AUTHINTERNALUSERS_1_PASS='$hash'"
    restart+=(mediamtx)
    ;;
  cert)
    san="DNS:$name.local"
    if $tunnel; then san+=",IP:$(config cloudflare.tunnelAddress --raw)"; fi
    openssl() { nix run --inputs-from "$repo" nixpkgs#openssl -- "$@"; }
    key="$(openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256)"
    # Apple requires <= 825 days and serverAuth.
    crt="$(openssl req -x509 -key <(echo "$key") -days 800 -subj "/CN=$name.local" \
      -CA <(op read op://clover/stream-ca/cert | base64 --decode) \
      -CAkey <(op read op://clover/stream-ca/key | base64 --decode) \
      -addext "basicConstraints=critical,CA:FALSE" -addext "keyUsage=critical,digitalSignature" \
      -addext "extendedKeyUsage=serverAuth" -addext "subjectAltName=$san")"
    put mediamtx.key "$key"
    put mediamtx.crt "$crt"
    restart+=(mediamtx)
    ;;
  tunnel)
    token="$(op read op://clover/clover-tunnel/password)"
    put cloudflared.token "$token"
    restart+=(cloudflared)
    ;;
  *) fail "unknown secret: $secret" ;;
  esac
done
if [ ${#restart[@]} -gt 0 ]; then script+=$'\n'"systemctl restart ${restart[*]}"; fi

as_root <<<"$script"
echo "Done. Wi-Fi changes apply at the next boot: ssh $target sudo reboot"
