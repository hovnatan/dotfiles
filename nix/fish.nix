# fish from a nixpkgs commit of its own (the nixpkgs-fish input in flake.nix):
# the pinned release branch has an older one. Upstream's release binary, as
# neovim.nix takes, would lose nixpkgs' patches: no path_helper reordering
# PATH on a Mac, completions found through NIX_PROFILES. The cost, while
# this file exists: a second copy of fish's dependencies, 1.5 GB on a Mac (its
# Python brings clang), about 0.25 GB on Linux. Bump: put a newer
# nixpkgs master commit in that input's URL, run `nix flake lock
# path:$HOME/.dotfiles/nix`, then scripts/check_nix_flake.sh, which fails
# while the binary cache lacks that fish for any system (2026-12-24)
{ pkgs, system, nixpkgs-fish }:

let
  inherit (nixpkgs-fish.legacyPackages.${system}) fish;
  warnIfRedundant = import ./warn-if-redundant.nix {
    inherit (pkgs) lib;
    name = "fish";
    inherit (fish) version;
    nixpkgsVersion = pkgs.fish.version;
    remedy = "delete this file and the nixpkgs-fish input and take pkgs.fish again (nix/flake.nix, nix/packages.nix, .github/workflows/configs.yml, tests.yml), or bump the input";
  };
in
warnIfRedundant fish
