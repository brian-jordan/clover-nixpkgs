# NixOS settings for the Linux builder VM, the flake output linux-builder. It builds
# aarch64-linux and x86_64-linux (through Rosetta) on an Apple silicon Mac.
{
  virtualisation.cores = 8;
  virtualisation.darwin-builder.memorySize = 16 * 1024; # MiB; one package's tests alone need about 7 GiB
  virtualisation.darwin-builder.diskSize = 100 * 1024; # MiB, only uses what it needs
}
