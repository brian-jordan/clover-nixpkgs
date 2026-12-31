#!/bin/bash
# Writes an Ubuntu live USB (8 GB or more) for running flash.sh on an x86_64 machine.
# Erases the drive.
#   ./ubuntu-usb.sh /dev/diskN      (find N with: diskutil list external)
set -euo pipefail

disk="${1:?usage: $0 /dev/diskN}"
url=https://releases.ubuntu.com/26.04
cache="$HOME/Library/Caches/clover-nixpkgs"

[[ "$disk" =~ ^/dev/disk[0-9]+$ ]] || { echo "error: give a whole disk, like /dev/disk4" >&2; exit 1; }
diskutil info "$disk" | grep -Eq 'Device Location: +External' ||
  { echo "error: $disk is not an external disk" >&2; exit 1; }

sums="$(curl -fsSL "$url/SHA256SUMS")"
iso="$(grep -o 'ubuntu-[0-9.]*-desktop-amd64\.iso' <<<"$sums" | sort -V | tail -1)"
file="$cache/$iso"
mkdir -p "$cache"
if [ ! -f "$file" ]; then
  curl -fL -o "$file.part" "$url/$iso"
  mv "$file.part" "$file"
fi
(cd "$cache" && grep " \*$iso\$" <<<"$sums" | shasum -a 256 -c) ||
  { rm -f "$file"; echo "error: download is damaged and was deleted; run again" >&2; exit 1; }

diskutil info "$disk" | grep -E 'Media Name|Disk Size'
read -rp "Erase $disk and write $iso? [y/N] " answer
[ "$answer" = y ] || exit 1
diskutil unmountDisk "$disk"
sudo dd if="$file" of="${disk/disk/rdisk}" bs=4m status=progress
diskutil eject "$disk"
