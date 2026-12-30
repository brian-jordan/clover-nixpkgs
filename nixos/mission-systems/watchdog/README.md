# watchdog

Orin Nano devkit with one IMX219 (160° lens). Config: `base.nix`.

Stream: `https://watchdog.local:8889/camera`, Wi-Fi only, user `clover`. See
[Camera stream](../../../README.md#camera-stream).

```shell
nix build --print-out-paths .#watchdog-toplevel
./tools/deploy/deploy.sh watchdog   # -l: over the cable
ssh watchdog sudo reboot
```
