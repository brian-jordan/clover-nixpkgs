# Cloudflare Tunnel for remote SSH and video. It only dials out; no ports are opened.
{ lib, ... }:

let
  # TODO: placeholder. Replace with the real tunnel's ID (not a secret).
  tunnelId = "00000000-0000-0000-0000-000000000000";
  credentialsFile = "/etc/secrets/cloudflared.json"; # deploy.sh

  router = "10.0.0.1"; # as in nixos/base.nix

  # Tunnel servers, from Cloudflare's "Tunnel with firewall" page. Pinned: there is no DNS.
  edge = {
    "region1.v2.argotunnel.com" = map (n: "198.41.192.${toString n}") [
      7
      27
      37
      47
      57
      67
      77
      107
      167
      227
    ];
    "region2.v2.argotunnel.com" = map (n: "198.41.200.${toString n}") [
      13
      23
      33
      43
      53
      63
      73
      113
      193
      233
    ];
  };

  # cloudflared asks this over TLS which regions to use when system DNS fails.
  dns = "1.1.1.1";

  destinations = [ dns ] ++ lib.concatLists (lib.attrValues edge);
in
{
  # The Wi-Fi still has no default route: these addresses only. route1 and route2 are base.nix's.
  networking.networkmanager.ensureProfiles.profiles.home-wifi.ipv4 = lib.listToAttrs (
    lib.imap0 (
      i: address: lib.nameValuePair "route${toString (i + 3)}" "${address}/32,${router}"
    ) destinations
  );

  networking.hosts = lib.mkMerge (
    lib.mapAttrsToList (name: addresses: lib.genAttrs addresses (_: [ name ])) edge
  );

  services.cloudflared = {
    enable = true;
    tunnels.${tunnelId} = {
      inherit credentialsFile;
      warp-routing.enabled = true;
      protocol = "quic"; # carries the video's UDP
      default = "http_status:404";
    };
  };

  systemd.services."cloudflared-tunnel-${tunnelId}" = {
    # Skipped, not failed, until deploy.sh has written the credentials.
    unitConfig.ConditionPathExists = credentialsFile;
    # Keep trying while the Wi-Fi or internet is down.
    startLimitIntervalSec = 0;
    serviceConfig.RestartSec = 10;
    # Go's resolver, so the names in DNS answers (with a trailing dot) match networking.hosts.
    environment.GODEBUG = "netdns=go";
  };
}
