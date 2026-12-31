# tmux from upstream's newest release: tmux publishes source only, and the
# pinned nixpkgs release has an older one. This is nixpkgs' own package with
# the version and the source swapped, so every machine compiles it once
# after a bump (21 s on an M-series Mac). Bump: the version below, then the hash from
# `nix flake prefetch github:tmux/tmux/<version>` (2026-12-14)
{ pkgs }:

let
  version = "3.8a";
  warnIfRedundant = import ./warn-if-redundant.nix {
    inherit (pkgs) lib;
    name = "tmux";
    inherit version;
    nixpkgsVersion = pkgs.tmux.version;
    remedy = "delete this file and take pkgs.tmux again (nix/flake.nix, nix/packages.nix, LOCAL_OK in scripts/check_nix_flake.sh, .github/workflows/tests.yml)";
  };
in
warnIfRedundant
  pkgs.tmux.overrideAttrs
{
  inherit version;
  src = pkgs.fetchFromGitHub {
    owner = "tmux";
    repo = "tmux";
    tag = version;
    hash = "sha256-mRgO/v2xjkkzmH5PjkQXJ3yjW4JzDM7ocHID/O/1cM8=";
  };
}
