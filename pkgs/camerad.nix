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
