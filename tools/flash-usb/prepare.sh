#!/bin/bash
# Puts a mission system's firmware flash script, with everything it needs, on a USB drive.
#   ./prepare.sh <usb-drive> <mission-system>
set -euo pipefail

usb="${1:?usage: $0 <usb-drive> <mission-system>}"
name="${2:?usage: $0 <usb-drive> <mission-system>}"
repo="$(cd "$(dirname "$0")/../.." && pwd)"
out="$(nix build --no-link --print-out-paths "$repo#$name-flash")"

echo "$out"/bin/* > "$usb/flash-program"
cp "$repo/tools/flash-usb/flash.sh" "$usb/"
# Leave out macOS-only file metadata, which Linux tar does not understand.
nix path-info -r "$out" | sed 's#^/##' |
  COPYFILE_DISABLE=1 tar -czf "$usb/flash.tar.gz" -C / -T - \
    --uid 0 --gid 0 --numeric-owner --no-xattrs --no-acls --no-mac-metadata
