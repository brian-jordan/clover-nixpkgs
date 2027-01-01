# clover-nixpkgs

NixOS for a Jetson Orin Nano devkit, built on
[jetpack-nixos](https://github.com/brian-jordan/jetpack-nixos).

## Layout

| Path | Contents |
| --- | --- |
| `flake.nix` | Inputs, build outputs for every mission system |
| `modules/camerad.nix` | `services.camerad`: publishes CSI camera frames on Zenoh |
| `modules/streamd.nix` | `services.streamd`: streams camerad's frames as H.264 via MediaMTX |
| `modules/zenoh.nix` | The shared `zenoh` user, so Zenoh services can share memory |
| `pkgs/` | Packages added to `pkgs` (`camerad`, `streamd`) |
| `nixos/base.nix` | All mission systems: Nix, SSH, users, bootloader, filesystems |
| `nixos/network.nix` | Part of `base.nix`: home Wi-Fi, Ethernet, time sync, mDNS |
| `nixos/cloudflare.nix` | Part of `base.nix`: Cloudflare WARP for [internet and remote access](#access-and-updates), and its kill switch |
| `nixos/imager.nix` | USB installer carrying a mission system and the password hash |
| `nixos/hardware/jetson.nix` | All Jetson systems and installers |
| `nixos/hardware/` | One file per board: SoM, carrier, firmware, interface names |
| `nixos/mission-systems/` | One directory per final system |
| `tools/linux-builder/` | VM on the Mac that runs Linux builds |
| `tools/deploy/` | Updates a running board or its secrets over Wi-Fi, the Mesh or Ethernet |
| `tools/ca/` | Creates the camera stream's CA |
| `tools/flash-usb/` | USB drives for flashing firmware from an x86_64 machine |

New mission system: add `nixos/mission-systems/<name>/base.nix` (import a board, set
`system.stateVersion`) and a `README.md`, and `git add` it. The flake picks up every directory
there and uses its name as the hostname.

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
nix build --print-out-paths .#<name>-toplevel
nix build --print-out-paths .#<name>-flash   # runs on x86_64 Linux
CLOVER_HASH="$(op read 'op://clover/sudo-auth/hash')" \
  nix build --print-out-paths --impure .#<name>-iso
```

The ISO contains the password hash. Keep the ISO and USB drive private.

## Install

1. Write the ISO to USB (erases it):

   ```shell
   diskutil unmountDisk /dev/diskN
   sudo dd if=result/iso/<name>-installer.iso of=/dev/rdiskN bs=4m status=progress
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
6. Over the cable, write the secrets and restart:

   ```shell
   ./tools/deploy/secrets.sh -l <name>
   ssh <name>-local sudo reboot
   ```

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
   ./tools/flash-usb/prepare.sh /Volumes/FLASH <name>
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

## Access and updates

Boards join the home Wi-Fi (`op://clover/home-wifi`, written by `secrets.sh`). All traffic but the
LAN (Wi-Fi, Ethernet) goes through Cloudflare WARP (team `clover-access`); device profile and
firewall are in clover-tf. Boards enroll with the service token `warp-client-id`/`warp-client-secret`
in `clover/cloudflare`. Check with `ssh <name> warp-cli status`.

- **Kill switch:** while WARP is down, only WARP itself and time sync leave the LAN
  (`sudo nft list table inet warp-killswitch`).
- **Remote access:** Cloudflare One devices reach each board at its Mesh IP (`100.96.0.0/12`),
  shown under Networking > Mesh in the dashboard, or at `<name>.private` while WARP is on. It
  lasts until the board enrolls again (reinstall): then run `secrets.sh <name> cert` and update
  `mission_system_ips` in clover-tf.

The deploy scripts try each route in turn and add the SSH entry they use if missing: `<name>` (Wi-Fi,
`<name>.local`), then `<name>-remote` (`<name>.private`), then `<name>-local` (Ethernet cable,
`192.168.6.2`). `secrets.sh <name> cert` looks up the Mesh IP with `cf`, which must be signed in.

```shell
./tools/deploy/deploy.sh <name>      # build, copy to the board, set for next boot
./tools/deploy/deploy.sh -r <name>   # the same, remote only (-l: cable only)
ssh <name> sudo reboot               # start it (or: ssh <name>-remote / <name>-local ...)
./tools/deploy/secrets.sh <name> [wifi|viewer|cert|cloudflare ...]   # from 1Password; default: all
```

The cable route sets the Mac's cabled Ethernet port to `192.168.6.4` if needed. After reinstalling a board,
run `ssh-keygen -R <name>`. To undo an update, choose the previous generation in the boot menu.

## Maintenance

```shell
nix flake check --no-build
nix fmt
nix flake check --no-build --override-input jetpack-nixos ../jetpack-nixos
```

## Camera stream

Systems with `services.streamd` serve `https://<name>.local:8889/camera` on the home Wi-Fi, and
`https://<name>.private:8889/camera` (or its Mesh IP) to Cloudflare One devices.
Log in as `clover` (`clover/stream-viewer`). The certificate lasts 800 days; `deploy.sh` warns
60 days before.

Setup, once:

1. Create `clover/stream-viewer` with a `password`, then save its `hash`:

   ```shell
   hash="argon2:$(printf '%s' "$(op read op://clover/stream-viewer/password)" |
     nix run nixpkgs#libargon2 -- "$(openssl rand -hex 8)" -id -e)"
   op item edit stream-viewer --vault clover "hash[password]=$hash"
   ```

2. Run `./tools/ca/create.sh`. Trust the `stream-ca.crt` it writes on each viewer, then delete it:
   - Mac: `sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain stream-ca.crt`
   - iPhone/iPad: AirDrop it, install it (Settings > General > VPN & Device Management), and
     enable it (Settings > General > About > Certificate Trust Settings).

New CA: archive `clover/stream-ca`, rerun step 2, then `secrets.sh <name> cert`.
Get `stream-ca.crt` again: `op read op://clover/stream-ca/cert | base64 --decode > stream-ca.crt`.
New password: change it, rerun step 1, then `secrets.sh <name> viewer`.

## Password

`passwd` on the device persists across rebuilds; also update `password` in `clover/sudo-auth`,
which the deploy scripts use. For new ISOs, update `password` and `hash`
(`nix run nixpkgs#mkpasswd -- -m yescrypt`) in the 1Password item `clover/sudo-auth`.
