# clover-nixpkgs

NixOS configuration for a Jetson Orin Nano devkit, built on
[jetpack-nixos](https://github.com/brian-jordan/jetpack-nixos).

## Layout

| Path | Contents |
| --- | --- |
| `flake.nix` | Inputs and the list of mission systems |
| `modules/common.nix` | Settings for every mission system: Nix, SSH, users, bootloader, filesystems |
| `modules/jetson.nix` | Jetson settings for every mission system and its USB installer |
| `modules/imager.nix` | The USB installer that carries a finished mission system and the password hash |
| `nixos/hardware/` | One file per board: module, carrier board and power mode |
| `nixos/mission-systems/` | One file per final system, which imports its board from `nixos/hardware/` |

To add a mission system, create `nixos/mission-systems/<name>.nix` and add the name to
`missionSystems` in `flake.nix`. Set `networking.hostName` in the new file. Run `git add` on the new
file, because flakes ignore untracked files.

## Installing a device

1. On an aarch64 Linux machine, build the installer ISO. It contains the finished system, so the
   device does not build anything or need internet access.

   The ISO also contains the `clover` password hash, which is not in this repo because the repo
   is public. Anyone with the ISO or the USB drive can read the hash, so keep both private.
   Copy the hash from 1Password to the build machine. For example, from a machine with the
   1Password CLI:

   ```shell
   op read "op://clover/sudo auth/hashed password" | ssh <build-machine> 'umask 077; cat > ~/clover-password.hash'
   ```

   Then, on the build machine:

   ```shell
   CLOVER_HASH_FILE=$HOME/clover-password.hash nix build .#iso-watchdog --impure
   ```

   Write it to a USB drive. **This erases the USB drive.** Check its name with `lsblk` first:

   ```shell
   sudo dd if=result/iso/watchdog-installer.iso of=/dev/sdX bs=4M oflag=sync status=progress
   ```

2. Flash the UEFI firmware, if needed. Follow the
   [jetpack-nixos README](https://github.com/brian-jordan/jetpack-nixos#getting-started),
   using `flash-orin-nano-super-devkit`. Flashing needs an x86_64 Linux machine. Then boot the
   device from the USB drive. It logs in as `nixos` without a password on the local console.
   To use SSH instead, run `passwd` on the console to set a password for `nixos`, then
   `ssh nixos@<device-ip>`.
3. Partition, format and mount the NVMe drive. **This erases the whole drive.** Check its name
   with `lsblk` first; these commands assume `/dev/nvme0n1`:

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

   `modules/common.nix` finds the partitions by the labels `BOOT` and `nixos`.
4. On the device, install the system and reboot:

   ```shell
   sudo install-mission-system
   sudo reboot
   ```

## Everyday use

```shell
# On the device, from a checkout of this repo: build and activate
sudo nixos-rebuild switch --flake .#watchdog

# Anywhere: evaluate without building, and format
nix flake check --no-build
nix fmt

# Update all inputs, or only jetpack-nixos
nix flake update
nix flake update jetpack-nixos

# Evaluate against a local jetpack-nixos checkout
nix flake check --no-build --override-input jetpack-nixos ../jetpack-nixos
```

Building a system needs an aarch64-linux machine or remote builder.

## Changing the password

Run `passwd` on the device. NixOS reads the hash file only when it first creates the user, so
a rebuild does not undo the change.

Before you build a new ISO, update both fields of the `sudo auth` item in 1Password: `password`, and
`hashed password` with the output of `nix run nixpkgs#mkpasswd -- -m yescrypt`.
