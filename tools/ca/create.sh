#!/bin/bash
# Creates the stream CA in 1Password (clover/stream-ca) and writes stream-ca.crt. Run once.
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
vault=clover
item=stream-ca
openssl() { nix run --inputs-from "$repo" nixpkgs#openssl -- "$@"; }
if op item get "$item" --vault "$vault" &>/dev/null; then
  echo "error: $vault/$item exists" >&2
  exit 1
fi
b64() { base64 <<<"$1" | tr -d '\n'; } # one line, so 1Password keeps the PEM intact

key="$(openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256)"
# Limits a leaked key to .local names and Mesh IPs.
cert="$(openssl req -x509 -key <(echo "$key") -days 3650 -subj "/CN=clover stream CA" \
  -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -addext "nameConstraints=critical,permitted;DNS:local,permitted;DNS:private,permitted;IP:100.96.0.0/255.240.0.0")"

printf '{"title":"%s","category":"SECURE_NOTE","fields":[%s,%s]}' "$item" \
  "{\"label\":\"key\",\"type\":\"CONCEALED\",\"value\":\"$(b64 "$key")\"}" \
  "{\"label\":\"cert\",\"type\":\"STRING\",\"value\":\"$(b64 "$cert")\"}" |
  op item create --vault "$vault" - >/dev/null
echo "$cert" > "$item.crt"
