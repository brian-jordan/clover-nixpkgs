# Cloudflare Tunnel for remote SSH and video. It only dials out; no ports are opened.
# The tunnel's routes and access rules are in the Cloudflare dashboard (team clover-access).
{ lib, pkgs, ... }:

let
  tokenFile = "/etc/secrets/cloudflared.token"; # deploy.sh

  # The board's address for remote devices; the dashboard routes it (/32) to the tunnel. Unlike the
  # Wi-Fi address it never changes. On loopback, because only cloudflared connects to it.
  address = "10.77.0.1";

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

  networking.interfaces.lo.ipv4.addresses = [
    {
      inherit address;
      prefixLength = 32;
    }
  ];

  services.streamd.additionalAddresses = [ address ];

  # Not services.cloudflared: it has no option for a dashboard tunnel's token.
  systemd.services.cloudflared = {
    description = "Cloudflare Tunnel";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];

    # Skipped, not failed, until deploy.sh has written the token.
    unitConfig.ConditionPathExists = tokenFile;
    # Keep trying while the Wi-Fi or internet is down.
    startLimitIntervalSec = 0;

    # Go's resolver, so the names in DNS answers (with a trailing dot) match networking.hosts.
    environment.GODEBUG = "netdns=go";

    serviceConfig = {
      # QUIC, to carry the video's UDP.
      ExecStart = "${lib.getExe pkgs.cloudflared} tunnel --no-autoupdate --edge-ip-version 4 --protocol quic run --token-file %d/token";
      LoadCredential = "token:${tokenFile}";
      Restart = "always";
      RestartSec = 10;

      DynamicUser = true;
      CapabilityBoundingSet = "";
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      NoNewPrivileges = true;
      PrivateDevices = true;
      ProtectClock = true;
      ProtectControlGroups = true;
      ProtectHome = true;
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      ProtectSystem = "strict";
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
        "AF_NETLINK"
        "AF_UNIX"
      ];
      RestrictNamespaces = true;
      RestrictRealtime = true;
      SystemCallArchitectures = "native";
      SystemCallFilter = [
        "@system-service"
        "~@privileged"
      ];
    };
  };
}
