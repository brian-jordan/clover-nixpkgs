#!/bin/bash
# Flashes Jetson firmware from a USB drive made by prepare.sh. Run on x86_64 Linux without
# Nix, such as an Ubuntu live USB, with the Jetson connected in recovery mode:
#   sudo bash <drive>/flash.sh
set -euo pipefail

here="$(dirname "$0")"
[ "$(id -u)" -eq 0 ] || { echo "error: run with sudo" >&2; exit 1; }
# The archive unpacks into /nix and is removed afterwards, so /nix must not exist yet.
[ ! -e /nix ] || { echo "error: /nix already exists on this machine" >&2; exit 1; }

trap 'rm -rf /nix' EXIT
tar -xzf "$here/flash.tar.gz" -C /
"$(cat "$here/flash-program")"
