# NixOS settings for the Linux builder VM, the flake output linux-builder. It builds
# aarch64-linux and x86_64-linux (through Rosetta) on an Apple silicon Mac.
let
  gib = 1024; # in MiB
in
{
  virtualisation.cores = 8;
  virtualisation.darwin-builder.memorySize = 16 * gib; # one package's tests alone need about 7 GiB
  virtualisation.darwin-builder.diskSize = 100 * gib; # only uses what it needs
}
