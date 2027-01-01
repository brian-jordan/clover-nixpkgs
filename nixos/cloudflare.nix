# Cloudflare WARP: all traffic goes through Cloudflare except the LAN (the split tunnel is in
# clover-tf), and Cloudflare One devices reach the board at its Mesh IP. Enrolls with a service
# token from the MDM file secrets.sh writes. While WARP is down, only WARP itself and time sync
# leave the LAN. Part of base.nix.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  mdmFile = "${config.clover.secretsDir}/warp-mdm.xml"; # secrets.sh
  nft = lib.getExe pkgs.nftables;
  table = "inet warp-killswitch";
  warpUnit = "cloudflare-warp.service";
  killswitchUnit = "warp-killswitch.service";

  # Checked at build time: if it failed to load at boot, the board would be online unfiltered.
  killswitch = pkgs.writeTextFile {
    name = "warp-killswitch.nft";
    checkPhase = ''
      ${lib.getExe' pkgs.buildPackages.util-linux "unshare"} -rn \
        ${lib.getExe pkgs.buildPackages.nftables} --check --file "$target"
    '';
    text = ''
      table ${table}
      delete table ${table}
      table ${table} {
        chain warp {
        }
        chain output {
          type filter hook output priority filter; policy drop;
          oifname { "lo", "${config.cloudflare.warpInterface}" } accept
          ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/4, 255.255.255.255 } accept
          ip daddr { ${lib.concatStringsSep ", " config.networking.timeServers} } udp dport 123 accept
          jump warp
        }
      }
    '';
  };

  # WARP's own traffic (tunnel, enrollment, DNS), matched by its cgroup, which only exists once
  # the service starts.
  allowWarp = ''flush chain ${table} warp; add rule ${table} warp socket cgroupv2 level 2 "system.slice/${warpUnit}" accept'';

  # QUIC's preferred UDP buffer size. MASQUE, WARP's tunnel protocol, runs on QUIC.
  quicBuffer = 7500000;
in
{
  options.cloudflare.warpInterface = lib.mkOption {
    type = lib.types.str;
    default = "CloudflareWARP";
    readOnly = true;
    description = "WARP's network interface, which carries the board's Mesh IP.";
  };

  config = {
    nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "cloudflare-warp";

    # For allowWarp's socket cgroupv2 match, which the Jetson kernel leaves out.
    boot.kernelPatches = [
      {
        name = "nft-socket";
        patch = null;
        structuredExtraConfig.NFT_SOCKET = lib.kernel.module;
      }
    ];

    # Replies from Cloudflare arrive on Wi-Fi, but WARP routes Cloudflare's addresses through its
    # interface, so a strict reverse-path check would drop its own tunnel.
    networking.firewall.checkReversePath = "loose";

    services.cloudflare-warp = {
      enable = true;
      openFirewall = false; # outbound only
    };

    # WARP rewrites /etc/resolv.conf while connected, so NetworkManager must leave it alone. Until
    # then, resolvconf writes this once at boot.
    networking.networkmanager.dns = "none";
    networking.nameservers = [ "1.1.1.1" ];

    boot.kernel.sysctl = {
      "net.core.rmem_max" = quicBuffer;
      "net.core.wmem_max" = quicBuffer;
    };

    # Loaded before any network comes up, like the NixOS firewall.
    systemd.services.warp-killswitch = {
      description = "Block traffic outside WARP and the LAN";
      wantedBy = [ "sysinit.target" ];
      wants = [ "network-pre.target" ];
      before = [ "network-pre.target" ];
      unitConfig.DefaultDependencies = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${nft} -f ${killswitch}";
      };
    };

    systemd.services.cloudflare-warp = {
      requires = [ killswitchUnit ];
      # Reloading the kill switch empties its warp chain, so restart with it.
      partOf = [ killswitchUnit ];
      after = [
        killswitchUnit
        "resolvconf.service"
      ];
      unitConfig.ConditionPathExists = mdmFile;
      serviceConfig = {
        ExecStartPre = [
          # Copied: WARP won't read its MDM file through a symlink.
          "+${pkgs.coreutils}/bin/cp --remove-destination ${mdmFile} ${config.services.cloudflare-warp.rootDir}/mdm.xml"
          "+${nft} '${allowWarp}'"
        ];
        # Without nscd, WARP resolves names itself, so allowWarp covers its DNS too.
        InaccessiblePaths = [ "/run/nscd" ];
      };
    };
  };
}
