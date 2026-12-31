# watchdog

Orin Nano devkit with one IMX219 (160° lens). Config: `base.nix`.

Stream: `https://watchdog.local:8889/camera`, Wi-Fi only, user `clover`. See
[Camera stream](../../../README.md#camera-stream).

```shell
nix build --print-out-paths .#watchdog-toplevel
./tools/deploy/deploy.sh watchdog   # -l: over the cable
ssh watchdog sudo reboot
```

## Remote access

`tunnel.nix` runs a Cloudflare Tunnel, so devices signed in to the Cloudflare One Client (team
`clover-access`) can reach the board away from home. The board can reach only Cloudflare's tunnel
servers, `1.1.1.1` and the time servers.

Remote devices use the board's fixed address `10.77.0.1`, for both SSH and video. In the dashboard,
route `10.77.0.1/32` to the tunnel.

The tunnel (`clover`), its routes and who may connect are set in the Cloudflare dashboard. Its
token (`eyJ...`) is the `password` of `clover/clover-tunnel`, and `deploy.sh` installs it. New
token: update the item, deploy and reboot.
