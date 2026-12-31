#!/bin/bash
# Builds a mission system from this repo (uncommitted changes included, untracked files
# not), copies it to its board, and sets it for the next boot.
#   ./tools/deploy/deploy.sh [-l] <mission-system>
set -euo pipefail
# shellcheck source=helpers.sh
source "$(dirname "$0")/helpers.sh"

toplevel="$(nix build --no-link --print-out-paths "$repo#$name-toplevel")"
# Built here, so unsigned; the board accepts it because clover is a trusted Nix user.
nix copy --no-check-sigs --to "ssh-ng://$target" "$toplevel"
crt="$(as_root <<END
nix-env -p /nix/var/nix/profiles/system --set $toplevel >&2
$toplevel/bin/switch-to-configuration boot >&2
cat /etc/secrets/mediamtx.crt 2>/dev/null || true
END
)"

openssl() { nix run --inputs-from "$repo" nixpkgs#openssl -- "$@"; }
streamd="$(config services.streamd.enable)"
if $streamd && ! openssl x509 -checkend 5184000 <<<"$crt" &>/dev/null; then
  echo "warning: the stream certificate is missing or expires within 60 days: run secrets.sh" >&2
fi
echo "Done. To start it now: ssh $target sudo reboot"
