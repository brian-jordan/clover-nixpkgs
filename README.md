# clover-nixpkgs

NixOS for a Jetson Orin Nano devkit, built on
[jetpack-nixos](https://github.com/brian-jordan/jetpack-nixos).

## Layout

| Path | Contents |
| --- | --- |
| `flake.nix` | Inputs, `missionSystems` list, build outputs |
| `modules/common.nix` | All mission systems: Nix, SSH, users, bootloader, filesystems |
| `modules/jetson.nix` | All Jetson systems and installers |
| `modules/imager.nix` | USB installer carrying a mission system and the password hash |
| `nixos/hardware/` | One file per board |
| `nixos/mission-systems/` | One file per final system |

New mission system: add `nixos/mission-systems/<name>.nix` (import a board, set
`networking.hostName` and `system.stateVersion`), add `<name>` to `missionSystems`, `git add` it.

## Linux builder

Builds run in a NixOS VM on the Mac (flake output `linux-builder`, settings in
`tools/linux-builder/builder.nix`). Determinate Nix's own builder
cannot build jetpack-nixos.

```shell
sudo ./tools/linux-builder/setup.sh install    # or: uninstall
nix config show external-builders              # must be empty
```

The VM starts on the first Linux build and stops after 10 idle minutes. Log:
`/var/log/linux-builder.log`.

The first build after installing can fail with `failed to start SSH master connection` while the
VM creates its disk and boots. Wait a minute and run it again.

## Build

```shell
nix build .#watchdog-toplevel
nix build .#watchdog-flash   # runs on x86_64 Linux
CLOVER_HASH="$(op read 'op://clover/sudo-auth/hash')" nix build --impure .#watchdog-iso
```

The ISO contains the password hash. Keep the ISO and USB drive private.

## Install

1. Write the ISO to USB (erases it):

   ```shell
   diskutil unmountDisk /dev/diskN
   sudo dd if=result/iso/watchdog-installer.iso of=/dev/rdiskN bs=4m status=progress
   ```

2. If needed, flash firmware: put the device in recovery mode, then run
   `sudo ./result/bin/initrd-flash-orin-nano-devkit` from `watchdog-flash` on x86_64 Linux.
3. Boot the USB. It auto-logs in as `nixos` on the console. For SSH, set a password with `passwd`.
4. Partition and mount the NVMe (erases it):

   ```shell
   sudo parted /dev/nvme0n1 -- mklabel gpt
   sudo parted /dev/nvme0n1 -- mkpart ESP fat32 1MiB 1GiB
   sudo parted /dev/nvme0n1 -- set 1 esp on
   sudo parted /dev/nvme0n1 -- mkpart root ext4 1GiB 100%
   sudo mkfs.fat -F 32 -n BOOT /dev/nvme0n1p1
   sudo mkfs.ext4 -L nixos /dev/nvme0n1p2
   sudo mount /dev/disk/by-label/nixos /mnt
   sudo mount --mkdir -o umask=0077 /dev/disk/by-label/BOOT /mnt/boot
   ```

5. `sudo install-mission-system && sudo reboot`

## Maintenance

```shell
sudo nixos-rebuild switch --flake .#watchdog   # on the device
nix flake check --no-build
nix fmt
nix flake update [jetpack-nixos]
nix flake check --no-build --override-input jetpack-nixos ../jetpack-nixos
```

## Password

`passwd` on the device persists across rebuilds. For new ISOs, update `password` and `hash`
(`nix run nixpkgs#mkpasswd -- -m yescrypt`) in the 1Password item `clover/sudo-auth`.
