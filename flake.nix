{
  description = "NixOS configuration for NVIDIA Jetson devices";

  inputs = {
    # Keep this on the same release that jetpack-nixos targets.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    jetpack-nixos = {
      url = "github:brian-jordan/jetpack-nixos";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    camerad = {
      url = "git+ssh://git@github.com/brian-jordan/camerad";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      jetpack-nixos,
      camerad,
      ...
    }:
    let
      inherit (nixpkgs) lib;

      # This repo's packages, added to pkgs.
      overlay = final: prev: {
        camerad = final.callPackage ./pkgs/camerad.nix { src = camerad; };
      };

      # Systems this repo is developed on; the hosts themselves are aarch64-linux.
      devSystems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];

      mkMissionSystem =
        name:
        lib.nixosSystem {
          modules = [
            jetpack-nixos.nixosModules.default
            { nixpkgs.overlays = [ overlay ]; }
            ./modules/common.nix
            ./modules/jetson.nix
            ./modules/camerad.nix
            ./nixos/mission-systems/${name}.nix
          ];
        };

      # Every final system. Each name is a file in nixos/mission-systems.
      missionSystems = lib.genAttrs [
        "watchdog"
      ] mkMissionSystem;

      # A USB installer that carries the finished mission system.
      mkIso =
        missionSystem:
        (lib.nixosSystem {
          modules = [
            jetpack-nixos.nixosModules.default
            ./modules/jetson.nix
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
            (import ./modules/imager.nix {
              inherit missionSystem;
              # Only set with --impure. See README.md.
              passwordHash = builtins.getEnv "CLOVER_HASH";
              wifiSsid = builtins.getEnv "CLOVER_WIFI_SSID";
              wifiPassword = builtins.getEnv "CLOVER_WIFI_PASSWORD";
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
        // lib.optionalAttrs (system == "aarch64-darwin") {
          linux-builder = nixpkgs.legacyPackages.aarch64-darwin.darwin.linux-builder-vz.override {
            modules = [ ./tools/linux-builder/builder.nix ];
          };
        }
      );

      formatter = lib.genAttrs devSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
