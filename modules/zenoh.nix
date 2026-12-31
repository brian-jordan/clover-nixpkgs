# The user Zenoh services share, so they can map each other's shared memory.
{ config, lib, ... }:

let
  inherit (lib) mkOption types;

  cfg = config.zenoh;
in
{
  options.zenoh = {
    createUser = lib.mkEnableOption "the shared zenoh user";

    user = mkOption {
      type = types.str;
      default = "zenoh";
      readOnly = true;
      description = "User and group of the Zenoh services.";
    };

    memlockLimit = mkOption {
      type = types.str;
      # camerad's pool: 8 IMX219 frames = 92.5 MiB.
      default = "100M";
      readOnly = true;
      description = "LimitMEMLOCK for the Zenoh services, which mlock the shared memory pool.";
    };
  };

  config = lib.mkIf cfg.createUser {
    users.users.${cfg.user} = {
      isSystemUser = true;
      group = cfg.user;
    };
    users.groups.${cfg.user} = { };
  };
}
