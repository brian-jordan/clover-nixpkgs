{
  description = "NixOS configuration for NVIDIA Jetson devices";

  inputs = {
    # Keep this on the same release that jetpack-nixos targets.
    nixpkgs.url = "git+https://github.com/NixOS/nixpkgs?ref=nixos-26.11&rev=1fbe61b5b2777efca71359c92e61e1a638760997&shallow=1";

    jetpack-nixos = {
      url = "git+https://github.com/brian-jordan/jetpack-nixos?ref=master&rev=bac51fdbfe4a9b446e681c1f01008e00da891c98&shallow=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    camerad = {
      url = "git+ssh://git@github.com/brian-jordan/camerad?ref=master&rev=ab1b0b8392b34dd7bcb134f5b04c291b3ab41dd0";
      flake = false;
    };

    streamd = {
      url = "git+ssh://git@github.com/brian-jordan/streamd?ref=master&rev=12a7b828c8d25d31223aeed7a50e13d10eb226d9";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      jetpack-nixos,
      camerad,
      streamd,
      ...
    }:
    let
      inherit (nixpkgs) lib;

      # This repo's packages, added to pkgs.
      overlay = final: prev: {
        camerad = final.callPackage ./pkgs/camerad.nix { src = camerad; };
        streamd = final.callPackage ./pkgs/streamd.nix { src = streamd; };
      };

      # Systems this repo is developed on; the hosts themselves are aarch64-linux.
      mac = "aarch64-darwin";
      devSystems = [
        mac
        "aarch64-linux"
        "x86_64-linux"
      ];

      # In both the mission systems and their installers.
      jetsonModules = [
        jetpack-nixos.nixosModules.default
        ./nixos/hardware/jetson.nix
      ];

      mkMissionSystem =
        name:
        lib.nixosSystem {
          modules = jetsonModules ++ [
            {
              nixpkgs.overlays = [ overlay ];
              networking.hostName = name;
            }
            ./nixos/base.nix
            ./modules/camerad.nix
            ./modules/streamd.nix
            ./nixos/mission-systems/${name}/base.nix
          ];
        };

      # Every final system: one per directory in nixos/mission-systems.
      missionSystems = lib.mapAttrs (name: _: mkMissionSystem name) (
        lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./nixos/mission-systems)
      );

      # A USB installer that carries the finished mission system.
      mkIso =
        missionSystem:
        (lib.nixosSystem {
          modules = jetsonModules ++ [
            # Boot the same board, kernel and JetPack version as the mission system.
            {
              hardware.nvidia-jetpack = {
                inherit (missionSystem.config.hardware.nvidia-jetpack)
                  som
                  carrierBoard
                  super
                  majorVersion
                  ;
              };
            }
            (import ./nixos/imager.nix {
              inherit missionSystem;
              # Only set with --impure. See README.md.
              passwordHash = builtins.getEnv "CLOVER_HASH";
            })
          ];
        }).config.system.build.isoImage;
    in
    {
      nixosConfigurations = missionSystems;

      packages = lib.genAttrs devSystems (
        system:
        lib.concatMapAttrs (name: missionSystem: {
          "${name}-toplevel" = missionSystem.config.system.build.toplevel;
          "${name}-flash" = missionSystem.config.system.build.flashScript;
          "${name}-iso" = mkIso missionSystem;
        }) missionSystems
        # The VM that runs Linux builds on this Mac. Installed by tools/linux-builder/setup.sh.
        // lib.optionalAttrs (system == mac) {
          linux-builder = nixpkgs.legacyPackages.${mac}.darwin.linux-builder-vz.override {
            modules = [ ./tools/linux-builder/builder.nix ];
          };
        }
      );

      formatter = lib.genAttrs devSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
