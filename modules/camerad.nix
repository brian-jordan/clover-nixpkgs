# camerad. https://github.com/brian-jordan/camerad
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
    enable = lib.mkEnableOption "camerad, a CSI camera publisher for Zenoh";

    package = lib.mkPackageOption pkgs "camerad" { };

    sensorId = mkOption {
      type = types.ints.unsigned;
      default = 0;
      description = "nvarguscamerasrc sensor-id.";
    };

    width = mkOption {
      type = types.ints.positive;
      default = 1280;
      description = "Frame width in pixels; must match a sensor mode nvarguscamerasrc lists.";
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
      description = "Zenoh key prefix, e.g. robot1/camera/frame/full.";
    };

    user = mkOption {
      type = types.str;
      default = "zenoh";
      description = ''
        Subscribers share memory only as this user (segments are mode 0600);
        others get frames copied over loopback. Other users must exist.
      '';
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

    users = lib.mkIf (cfg.user == "zenoh") {
      users.zenoh = {
        isSystemUser = true;
        group = "zenoh";
      };
      groups.zenoh = { };
    };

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
        # nvarguscamerasrc, nvvidconv, appsink.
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
        User = cfg.user;
        Group = config.users.users.${cfg.user}.group;
        # /dev/nvmap, /dev/nvhost-*
        SupplementaryGroups = [ "video" ];
        CacheDirectory = "camerad";
        Restart = "always";
        RestartSec = 2;
        # Zenoh pool: 8 IMX219 frames = 92.5 MiB.
        LimitMEMLOCK = "100M";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
      };
    };
  };
}
