{
  lib,
  rustPlatform,
  pkg-config,
  gst_all_1,
  src,
}:

rustPlatform.buildRustPackage {
  pname = "streamd";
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

  # For tests/encode.rs.
  checkInputs = [
    gst_all_1.gst-plugins-bad
    gst_all_1.gst-plugins-ugly
  ];

  meta = {
    description = "H.264-encodes Zenoh camera frames and publishes them to MediaMTX";
    mainProgram = "streamd";
    platforms = lib.platforms.linux;
  };
}
