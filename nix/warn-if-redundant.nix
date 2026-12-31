# Wraps a package that nix/<name>.nix supplies because the pinned nixpkgs has an
# older one, warning once nixpkgs has caught up. scripts/check_nix_flake.sh
# fails on an evaluation warning, so the lock bump that makes the file
# redundant is stopped there.
{ lib, name, version, nixpkgsVersion, remedy }:

lib.warnIf (lib.versionAtLeast nixpkgsVersion version)
  "nix/${name}.nix: the pinned nixpkgs has ${name} ${nixpkgsVersion}; ${remedy}"
