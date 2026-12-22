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
| `tools/linux-builder/` | VM on the Mac that runs Linux builds |
| `tools/deploy/` | Updates a running board over the local network |
| `tools/flash-usb/` | USB drives for flashing firmware from an x86_64 machine |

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
nix build --print-out-paths .#watchdog-toplevel
nix build --print-out-paths .#watchdog-flash   # runs on x86_64 Linux
CLOVER_HASH="$(op read 'op://clover/sudo-auth/hash')" nix build --print-out-paths --impure .#watchdog-iso
```

The ISO contains the password hash. Keep the ISO and USB drive private.

## Install

1. Write the ISO to USB (erases it):

   ```shell
   diskutil unmountDisk /dev/diskN
   sudo dd if=result/iso/watchdog-installer.iso of=/dev/rdiskN bs=4m status=progress
   ```

2. If needed, flash firmware (see [Firmware](#firmware)), then remove the FC REC jumper.
3. Open the [console](#console), plug in the USB drive and power on. If it doesn't boot the USB,
   press Esc and choose it in Boot Manager. The installer logs in as `nixos`.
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

5. `sudo install-mission-system && sudo reboot`, and remove the USB drive.

### Console

Connect a 3.3 V USB-to-serial adapter to the UART pins on the J14 button header: adapter TX to
RXD, RX to TXD, GND to GND. Then:

```shell
tio --list                              # find the adapter
tio -b 115200 /dev/tty.usbserial-XXXX   # Ctrl-T Q to quit
```

## Firmware

Flashing needs x86_64 Linux. Use the 2016 MacBook Pro booted from an Ubuntu live USB, which
leaves macOS untouched. You need two USB drives, a USB-C hub, and a USB keyboard in case the
built-in one doesn't work in Ubuntu.

1. On the Mac, make the Ubuntu drive (8 GB or more; erases it):

   ```shell
   diskutil list external
   ./tools/flash-usb/ubuntu-usb.sh /dev/diskN
   ```

2. Make the flash drive (erases it):

   ```shell
   diskutil eraseDisk ExFAT FLASH /dev/diskN
   ./tools/flash-usb/prepare.sh /Volumes/FLASH watchdog
   diskutil eject /Volumes/FLASH
   ```

3. Put the Jetson in recovery mode: power off, connect FC REC to GND on the button header,
   power on. Connect its USB-C port to the 2016 MacBook, directly rather than through the hub.
4. Boot the 2016 MacBook from the Ubuntu drive: hold Option at startup, choose EFI Boot, then
   Try Ubuntu.
5. Open Terminal and check for the Jetson: `lsusb | grep 0955` lists `NVIDIA Corp. APX`.
6. Plug in the flash drive and run:

   ```shell
   sudo bash /media/$USER/FLASH/flash.sh
   ```

   It unpacks into `/nix`, flashes, and deletes `/nix` again. Shut down, remove the jumper,
   and the 2016 MacBook starts macOS as before.

## Update a board

From the Mac, with the board cabled to it or on the same LAN:

```shell
./tools/deploy/deploy.sh watchdog   # build this repo, copy it to the board, set it for next boot
ssh watchdog sudo reboot            # start it
```

The script adds `Host watchdog` to `~/.ssh/config` if needed. If the Mac has no address on
`192.168.6.0/24`, it sets the Ethernet port cabled straight to the board to `192.168.6.4`
(asks for your Mac password; a port on a LAN with DHCP is left alone). It checks that the board
answers as `watchdog` before changing anything on it, and reads the board's sudo password from
1Password (`op://clover/sudo-auth/password`). After reinstalling a
board, clear its old host key with `ssh-keygen -R watchdog`. To undo an update, choose the
previous generation in the boot menu, or run `sudo nixos-rebuild switch --rollback` on the board.

## Maintenance

```shell
nix flake check --no-build
nix fmt
nix flake update [jetpack-nixos]
nix flake check --no-build --override-input jetpack-nixos ../jetpack-nixos
```

## Password

`passwd` on the device persists across rebuilds; also update `password` in `clover/sudo-auth`,
which `deploy.sh` uses. For new ISOs, update `password` and `hash`
(`nix run nixpkgs#mkpasswd -- -m yescrypt`) in the 1Password item `clover/sudo-auth`.
