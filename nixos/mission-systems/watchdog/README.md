# watchdog

Orin Nano devkit with one IMX219 (160° lens). Config: `base.nix`.

Stream: `https://watchdog.local:8889/camera` on Wi-Fi, or `https://watchdog.private:8889/camera` remotely; user `clover`. See
[Camera stream](../../../README.md#camera-stream).

Remote: `watchdog.private`. See [Access and updates](../../../README.md#access-and-updates).

```shell
nix build --print-out-paths .#watchdog-toplevel
./tools/deploy/deploy.sh watchdog   # -r: remote only, -l: cable only
ssh watchdog sudo reboot
```
