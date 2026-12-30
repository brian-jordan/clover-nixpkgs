# The user Zenoh services share, so they can map each other's shared memory.
{ config, lib, ... }:
{
  options.zenoh.createUser = lib.mkEnableOption "the shared zenoh user";

  config = lib.mkIf config.zenoh.createUser {
    users.users.zenoh = {
      isSystemUser = true;
      group = "zenoh";
    };
    users.groups.zenoh = { };
  };
}
