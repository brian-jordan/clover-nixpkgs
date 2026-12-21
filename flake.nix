{
  description = "NixOS configuration for NVIDIA Jetson devices";

  inputs = {
    # Keep this on the same release that jetpack-nixos targets.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    jetpack-nixos = {
      url = "github:brian-jordan/jetpack-nixos";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      jetpack-nixos,
      ...
    }:
    let
      inherit (nixpkgs) lib;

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
            ./modules/common.nix
            ./modules/jetson.nix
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
              passwordHashFile = builtins.getEnv "CLOVER_HASH_FILE";
            })
          ];
        }).config.system.build.isoImage;
    in
    {
      nixosConfigurations = missionSystems;

      # iso-watchdog, and one more for each other mission system.
      packages.aarch64-linux = lib.mapAttrs' (
        name: missionSystem: lib.nameValuePair "iso-${name}" (mkIso missionSystem)
      ) missionSystems;

      formatter = lib.genAttrs devSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
