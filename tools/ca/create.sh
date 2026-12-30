#!/bin/bash
# Creates the stream CA in clover/stream-ca and writes stream-ca.crt. Run once.
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
openssl() { nix run --inputs-from "$repo" nixpkgs#openssl -- "$@"; }
b64() { base64 <<<"$1" | tr -d '\n'; } # one line, so 1Password keeps the PEM intact

key="$(openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256)"
# Limits a leaked key to .local names.
cert="$(openssl req -x509 -key <(echo "$key") -days 3650 -subj "/CN=clover stream CA" \
  -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -addext "nameConstraints=critical,permitted;DNS:local,excluded;IP:0.0.0.0/0.0.0.0,excluded;IP:::/::")"

printf '{"title":"stream-ca","category":"SECURE_NOTE","fields":[%s,%s]}' \
  "{\"label\":\"key\",\"type\":\"CONCEALED\",\"value\":\"$(b64 "$key")\"}" \
  "{\"label\":\"cert\",\"type\":\"STRING\",\"value\":\"$(b64 "$cert")\"}" |
  op item create --vault clover - >/dev/null
echo "$cert" > stream-ca.crt
