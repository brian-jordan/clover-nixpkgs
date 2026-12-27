# camerad: captures frames from a CSI camera with nvarguscamerasrc and
# publishes them on Zenoh. See https://github.com/brian-jordan/camerad.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib) mkOption types;

  cfg = config.services.camerad;
in
{
  options.services.camerad = {
    enable = lib.mkEnableOption "camerad, which publishes CSI camera frames on Zenoh";

    package = lib.mkPackageOption pkgs "camerad" { };

    sensorId = mkOption {
      type = types.ints.unsigned;
      default = 0;
      description = "Camera connector, as nvarguscamerasrc numbers them.";
    };

    width = mkOption {
      type = types.ints.positive;
      default = 1280;
      description = "Frame width in pixels. Use a sensor mode nvarguscamerasrc prints when it starts.";
    };

    height = mkOption {
      type = types.ints.positive;
      default = 720;
      description = "Frame height in pixels.";
    };

    frameRate = mkOption {
      type = types.ints.positive;
      default = 30;
      description = "Frames per second.";
    };

    namespace = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "robot1";
      description = "Zenoh namespace put in front of every key, such as robot1/camera/frame/full.";
    };

    logLevel = mkOption {
      type = types.str;
      default = "info";
      example = "camerad=debug,zenoh=warn";
      description = "RUST_LOG filter.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.nvargus-daemon.enable = true;

    users.users.camerad = {
      isSystemUser = true;
      group = "camerad";
      # /dev/nvmap and /dev/nvhost-* belong to the video group.
      extraGroups = [ "video" ];
    };
    users.groups.camerad = { };

    systemd.services.camerad = {
      description = "Publish CSI camera frames on Zenoh";
      wantedBy = [ "multi-user.target" ];
      requires = [ "nvargus-daemon.service" ];
      after = [
        "nvargus-daemon.service"
        "network.target"
      ];

      environment = {
        CAMERAD_SENSOR_ID = toString cfg.sensorId;
        CAMERAD_WIDTH = toString cfg.width;
        CAMERAD_HEIGHT = toString cfg.height;
        CAMERAD_FRAME_RATE = toString cfg.frameRate;
        RUST_LOG = cfg.logLevel;
        # nvarguscamerasrc and nvvidconv, and the stock plugins (appsink).
        GST_PLUGIN_SYSTEM_PATH_1_0 = lib.makeSearchPath "lib/gstreamer-1.0" [
          pkgs.nvidia-jetpack.l4t-gstreamer
          pkgs.gst_all_1.gstreamer.out
          pkgs.gst_all_1.gst-plugins-base
        ];
        GST_REGISTRY = "%C/camerad/gst-registry.bin";
      }
      // lib.optionalAttrs (cfg.namespace != null) { CAMERAD_NAMESPACE = cfg.namespace; };

      serviceConfig = {
        ExecStart = lib.getExe cfg.package;
        User = "camerad";
        Group = "camerad";
        CacheDirectory = "camerad";
        Restart = "always";
        RestartSec = 2;
        # Zenoh mlocks its frame pool: 8 full-size IMX219 frames are 92.5 MiB.
        LimitMEMLOCK = "100M";
        # nvargus-daemon's socket is /tmp/argus_socket, so no PrivateTmp.
        # Zenoh shared memory lives in /dev/shm, so no PrivateDevices.
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
      };
    };
  };
}
