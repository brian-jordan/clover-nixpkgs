# Cloudflare Tunnel for remote access. Outbound only. Part of base.nix.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  tokenFile = "${config.clover.secretsDir}/cloudflared.token"; # secrets.sh

  inherit (config.clover) router;

  dns = "1.1.1.1";

  # QUIC's preferred UDP buffer size.
  quicBuffer = 7500000;
in
{
  options.cloudflare.tunnelAddress = lib.mkOption {
    type = lib.types.str;
    default = "10.77.0.1";
    readOnly = true;
    description = "Fixed address for remote devices, routed to the tunnel.";
  };

  config.networking.interfaces.lo.ipv4.addresses = [
    {
      address = config.cloudflare.tunnelAddress;
      prefixLength = 32;
    }
  ];

  # No default route, so only these. route1-2 are in network.nix.
  config.networking.networkmanager.ensureProfiles.profiles.home-wifi.ipv4 = {
    dns = "${dns};";
    route3 = "${dns}/32,${router}";
    route4 = "198.41.192.0/24,${router}"; # tunnel servers, region1
    route5 = "198.41.200.0/24,${router}"; # tunnel servers, region2
    # api.cftunnel.com, for --post-quantum. From DNS: may change.
    route6 = "104.18.0.109/32,${router}";
    route7 = "104.18.1.109/32,${router}";
  };

  config.boot.kernel.sysctl = {
    "net.core.rmem_max" = quicBuffer;
    "net.core.wmem_max" = quicBuffer;
  };

  config.systemd.services.cloudflared = {
    description = "Cloudflare Tunnel";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];

    unitConfig.ConditionPathExists = tokenFile;
    # Retry while offline.
    startLimitIntervalSec = 0;

    serviceConfig = {
      # quic carries UDP. --post-quantum: no classical fallback.
      ExecStart = "${lib.getExe pkgs.cloudflared} tunnel --no-autoupdate --edge-ip-version 4 --protocol quic --post-quantum run --token-file %d/token";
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
