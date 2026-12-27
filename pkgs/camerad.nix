{
  lib,
  rustPlatform,
  pkg-config,
  gst_all_1,
  src,
}:

rustPlatform.buildRustPackage {
  pname = "camerad";
  version = (lib.importTOML "${src}/Cargo.toml").package.version;
  inherit src;

  cargoLock = {
    lockFile = "${src}/Cargo.lock";
    # clover-apis is a private repository fetched over SSH. builtins.fetchGit
    # fetches it while evaluating, with your SSH keys, which a sandboxed
    # fetcher could not use.
    allowBuiltinFetchGit = true;
  };

  nativeBuildInputs = [ pkg-config ];

  buildInputs = [
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
  ];

  meta = {
    description = "Captures frames from a Jetson CSI camera and publishes them on Zenoh";
    mainProgram = "camerad";
    platforms = lib.platforms.linux;
  };
}
