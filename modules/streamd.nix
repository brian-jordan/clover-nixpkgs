# streamd and MediaMTX. https://github.com/brian-jordan/streamd
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib) mkOption types;

  cfg = config.services.streamd;

  rtspPort = 8554;
  webrtcPort = 8889;
  webrtcUdpPort = 8189;

  # Viewers use the home Wi-Fi.
  inherit (config.networking.networkmanager.ensureProfiles.profiles) home-wifi;
  wifi = home-wifi.connection.interface-name;

  creds = "/run/credentials/mediamtx.service";
in
{
  imports = [ ./zenoh.nix ];

  options.services.streamd = {
    enable = lib.mkEnableOption "streamd, an H.264 streamer for camerad";

    package = lib.mkPackageOption pkgs "streamd" { };

    namespace = mkOption {
      type = types.nullOr types.str;
      default = config.services.camerad.namespace;
      defaultText = lib.literalExpression "config.services.camerad.namespace";
      example = "robot1";
      description = "camerad's Zenoh namespace.";
    };

    key = mkOption {
      type = types.str;
      default = "camera/frame/full";
      description = "Zenoh key of the NV12 frames, without namespace.";
    };

    bitrate = mkOption {
      type = types.ints.positive;
      default = 4000;
      description = "H.264 bitrate in kbit/s.";
    };

    additionalAddresses = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "10.77.0.1" ];
      description = "Addresses viewers can use for the video besides the home Wi-Fi's.";
    };

    logLevel = mkOption {
      type = types.str;
      default = "info";
      example = "streamd=debug,zenoh=warn";
      description = "RUST_LOG filter.";
    };
  };

  config = lib.mkIf cfg.enable {
    zenoh.createUser = true;

    systemd.services.streamd = {
      description = "Stream camera frames to MediaMTX";
      wantedBy = [ "multi-user.target" ];
      wants = [ "mediamtx.service" ];
      after = [
        "network.target"
        "mediamtx.service"
      ];

      environment = {
        STREAMD_KEY = cfg.key;
        STREAMD_RTSP_URL = "rtsp://127.0.0.1:${toString rtspPort}/camera";
        STREAMD_BITRATE = toString cfg.bitrate;
        RUST_LOG = cfg.logLevel;
        # appsrc, rtph264pay, h264parse, x264enc, rtspclientsink
        GST_PLUGIN_SYSTEM_PATH_1_0 = lib.makeSearchPath "lib/gstreamer-1.0" (
          with pkgs.gst_all_1;
          [
            gstreamer.out
            gst-plugins-base
            gst-plugins-good
            gst-plugins-bad
            gst-plugins-ugly
            gst-rtsp-server
          ]
        );
        GST_REGISTRY = "%C/streamd/gst-registry.bin";
      }
      // lib.optionalAttrs (cfg.namespace != null) { STREAMD_NAMESPACE = cfg.namespace; };

      serviceConfig = {
        ExecStart = lib.getExe cfg.package;
        # Shares memory with the other Zenoh services.
        User = "zenoh";
        Group = "zenoh";
        CacheDirectory = "streamd";
        Restart = "always";
        RestartSec = 2;
        # Zenoh mlocks camerad's pool when mapping it. Same as camerad's.
        LimitMEMLOCK = "100M";
        # No PrivateTmp/PrivateDevices: Zenoh SHM.
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
      };
    };

    services.mediamtx = {
      enable = true;
      settings = {
        logLevel = "info";

        authMethod = "internal";
        authInternalUsers = [
          {
            user = "any";
            pass = "";
            ips = [
              "127.0.0.1"
              "::1"
            ];
            permissions = [ { action = "publish"; } ];
          }
          # Real hash from /etc/secrets/mediamtx.env (installer); this one matches nothing.
          {
            user = "clover";
            pass = "sha256:R7gpeTRfcTGLyGQot9OfNI+mVGSK+hqHMHzEuT/1V30=";
            ips = [ ]; # see firewall
            permissions = [ { action = "read"; } ];
          }
        ];

        rtsp = true;
        rtspAddress = "127.0.0.1:${toString rtspPort}";
        rtspTransports = [ "tcp" ];

        # No STUN: no internet.
        webrtc = true;
        webrtcAddress = ":${toString webrtcPort}";
        webrtcEncryption = true;
        webrtcServerKey = "${creds}/tls.key";
        webrtcServerCert = "${creds}/tls.crt";
        webrtcLocalUDPAddress = ":${toString webrtcUdpPort}";
        webrtcLocalTCPAddress = "";
        webrtcIPsFromInterfaces = true;
        webrtcIPsFromInterfacesList = [ wifi ];
        webrtcAdditionalHosts = cfg.additionalAddresses;
        webrtcICEServers2 = [ ];

        rtmp = false;
        hls = false;
        srt = false;
        moq = false;

        paths.camera.source = "publisher";
      };
    };

    # From the installer (env) and deploy.sh (TLS).
    systemd.services.mediamtx.serviceConfig = {
      EnvironmentFile = "/etc/secrets/mediamtx.env";
      LoadCredential = [
        "tls.key:/etc/secrets/mediamtx.key"
        "tls.crt:/etc/secrets/mediamtx.crt"
      ];
    };

    networking.firewall.interfaces.${wifi} = {
      allowedTCPPorts = [ webrtcPort ];
      allowedUDPPorts = [ webrtcUdpPort ];
    };
  };
}
