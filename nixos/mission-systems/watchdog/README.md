# watchdog

Orin Nano devkit with one IMX219 (160° lens). Config: `base.nix`.

Stream: `https://watchdog.local:8889/camera`, Wi-Fi only, user `clover`. See
[Camera stream](../../../README.md#camera-stream).

Remote: `10.77.0.1`. See [Remote access](../../../README.md#remote-access).

```shell
nix build --print-out-paths .#watchdog-toplevel
./tools/deploy/deploy.sh watchdog   # -r: remote only, -l: cable only
ssh watchdog sudo reboot
```
