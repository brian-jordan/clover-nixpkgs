#!/bin/bash
# Writes secrets from 1Password to the board and restarts what uses them. Default: all the
# system uses. A new board has no Wi-Fi yet: use -l.
#   ./tools/deploy/secrets.sh [-r|-l] <mission-system> [wifi|viewer|cert|cloudflare ...]
set -euo pipefail
# shellcheck source=helpers.sh
source "$(dirname "$0")/helpers.sh"

streamd="$(config services.streamd.enable)"
secrets=("$@")
if [ $# -eq 0 ]; then
  secrets=(wifi cloudflare)
  if $streamd; then secrets+=(viewer cert); fi
fi

script="umask 077"
put() { script+=$'\n'"cat > $secrets_dir/$1 <<'END'"$'\n'"$2"$'\n'"END"; }
restart=()
for secret in "${secrets[@]}"; do
  case "$secret" in
  wifi)
    ssid="$(op read "$vault/home-wifi/ssid")"
    password="$(op read "$vault/home-wifi/password")"
    [[ "$ssid$password" != *\'* ]] || fail "the Wi-Fi name or password contains '"
    put wifi.env "HOME_WIFI_SSID='$ssid'"$'\n'"HOME_WIFI_PASSWORD='$password'"
    ;;
  viewer)
    hash="$(op read "$vault/stream-viewer/hash")"
    put mediamtx.env "MTX_AUTHINTERNALUSERS_1_PASS='$hash'"
    restart+=(mediamtx)
    ;;
  cert)
    san="DNS:$mdns,DNS:$name.private"
    # Mesh IP from the board's newest WARP registration.
    ip="$(cf zero-trust devices registrations list -q --search "$name" |
      jq -r --arg name "$name" '[.[] | select(.device.name == $name)] | max_by(.last_seen_at) | .virtual_ipv4 // empty' || true)"
    if [ -n "$ip" ]; then
      san+=",IP:$ip"
    else
      echo "warning: no Mesh IP for $name (is cf signed in? is WARP up?). Then: $0 $name cert" >&2
    fi
    key="$(openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256)"
    # Apple requires <= 825 days and serverAuth.
    crt="$(openssl req -x509 -key <(echo "$key") -days 800 -subj "/CN=$mdns" \
      -CA <(op read "$vault/stream-ca/cert" | base64 --decode) \
      -CAkey <(op read "$vault/stream-ca/key" | base64 --decode) \
      -addext "basicConstraints=critical,CA:FALSE" -addext "keyUsage=critical,digitalSignature" \
      -addext "extendedKeyUsage=serverAuth" -addext "subjectAltName=$san")"
    put mediamtx.key "$key"
    put mediamtx.crt "$crt"
    restart+=(mediamtx)
    ;;
  cloudflare)
    id="$(op read "$vault/cloudflare/warp-client-id")"
    client_secret="$(op read "$vault/cloudflare/warp-client-secret")"
    put warp-mdm.xml "<dict>
  <key>organization</key><string>clover-access</string>
  <key>auth_client_id</key><string>$id</string>
  <key>auth_client_secret</key><string>$client_secret</string>
  <key>auto_connect</key><integer>1</integer>
  <key>onboarding</key><false/>
</dict>"
    restart+=(cloudflare-warp)
    ;;
  *) fail "unknown secret: $secret" ;;
  esac
done
if [ ${#restart[@]} -gt 0 ]; then script+=$'\n'"systemctl restart ${restart[*]}"; fi

as_root <<<"$script"
echo "Done. Wi-Fi changes apply at the next boot: ssh $target sudo reboot"
