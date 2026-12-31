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

  mediamtx = "mediamtx.service";
  cacheDir = "streamd";

  localhost = "127.0.0.1";
  rtspAddress = "${localhost}:8554";
  streamPath = "camera";
  webrtcPort = 8889;
  webrtcUdpPort = 8189;

  creds = "/run/credentials/${mediamtx}";
in
{
  imports = [ ./zenoh.nix ];

  options.services.streamd = {
    enable = lib.mkEnableOption "streamd, an H.264 streamer for camerad";

    package = lib.mkPackageOption pkgs "streamd" { };

    namespace = mkOption {
      type = types.str;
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

    connectionInterface = mkOption {
      type = types.str;
      example = "wlan0";
      description = "Network interface viewers connect on. Its firewall is opened to WebRTC.";
    };

    secretsDir = mkOption {
      type = types.str;
      example = "/etc/secrets";
      description = "Directory holding mediamtx.env, mediamtx.key and mediamtx.crt.";
    };

    additionalAddresses = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "10.77.0.1" ];
      description = "Extra addresses viewers can reach the video at.";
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
      wants = [ mediamtx ];
      after = [
        "network.target"
        mediamtx
      ];

      environment = {
        STREAMD_KEY = cfg.key;
        STREAMD_RTSP_URL = "rtsp://${rtspAddress}/${streamPath}";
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
        GST_REGISTRY = "%C/${cacheDir}/gst-registry.bin";
        STREAMD_NAMESPACE = cfg.namespace;
      };

      serviceConfig = {
        ExecStart = lib.getExe cfg.package;
        # Shares memory with the other Zenoh services.
        User = config.zenoh.user;
        Group = config.zenoh.user;
        CacheDirectory = cacheDir;
        Restart = "always";
        RestartSec = 2;
        LimitMEMLOCK = config.zenoh.memlockLimit;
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
              localhost
              "::1"
            ];
            permissions = [ { action = "publish"; } ];
          }
          # Real hash from mediamtx.env (secrets.sh); this one matches nothing.
          {
            user = "clover";
            pass = "sha256:R7gpeTRfcTGLyGQot9OfNI+mVGSK+hqHMHzEuT/1V30=";
            ips = [ ]; # see firewall
            permissions = [ { action = "read"; } ];
          }
        ];

        rtsp = true;
        inherit rtspAddress;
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
        webrtcIPsFromInterfacesList = [ cfg.connectionInterface ];
        webrtcAdditionalHosts = cfg.additionalAddresses;
        webrtcICEServers2 = [ ];

        rtmp = false;
        hls = false;
        srt = false;
        moq = false;

        paths.${streamPath}.source = "publisher";
      };
    };

    # From secrets.sh.
    systemd.services.mediamtx.serviceConfig = {
      EnvironmentFile = "${cfg.secretsDir}/mediamtx.env";
      LoadCredential = [
        "tls.key:${cfg.secretsDir}/mediamtx.key"
        "tls.crt:${cfg.secretsDir}/mediamtx.crt"
      ];
    };

    networking.firewall.interfaces.${cfg.connectionInterface} = {
      allowedTCPPorts = [ webrtcPort ];
      allowedUDPPorts = [ webrtcUdpPort ];
    };
  };
}
