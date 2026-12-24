# fish from a nixpkgs commit of its own (the nixpkgs-fish input in flake.nix):
# the pinned release branch has an older one. Upstream's release binary, as
# neovim.nix takes, would lose nixpkgs' patches: no path_helper reordering
# PATH on a Mac, completions found through NIX_PROFILES. Bump: put a newer
# nixpkgs master commit in that input's URL, run `nix flake lock
# path:$HOME/.dotfiles/nix`, then scripts/check_nix_flake.sh, which fails
# while the binary cache lacks that fish for any system (2026-12-24)
{ pkgs, system, nixpkgs-fish }:

let
  inherit (nixpkgs-fish.legacyPackages.${system}) fish;
  nixpkgsVersion = pkgs.fish.version;
in
# scripts/check_nix_flake.sh fails on an evaluation warning, so the lock bump
# that makes this file redundant is stopped there.
pkgs.lib.warnIf (pkgs.lib.versionAtLeast nixpkgsVersion fish.version)
  "nix/fish.nix: the pinned nixpkgs has fish ${nixpkgsVersion}; delete this file and the nixpkgs-fish input and take pkgs.fish again (nix/flake.nix, nix/packages.nix, .github/workflows/configs.yml, tests.yml), or bump the input"
  fish
