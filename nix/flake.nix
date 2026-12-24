# Nix package set: the curated CLI tools every machine gets from Nix, pinned
# by flake.lock so each one resolves the same builds. On Linux it replaces the
# distro's package manager for these tools; on macOS it replaces the Brewfile's
# formulae (the Brewfile keeps casks, App Store apps and VS Code extensions).
# Installing Nix itself: README.md, "Nix packages".
#
# Install:  nix profile add path:$HOME/.dotfiles/nix         (once per machine)
# Apply:    nix profile upgrade nix                            (after the list or lock changed;
#                                                               `dotup` does this)
#           scripts/macos/nix_apps.sh                          (a Mac, after an upgrade by hand:
#                                                               the set's .app copies; `dotup` too)
# Bump:     nix flake update --flake path:$HOME/.dotfiles/nix  then commit flake.lock and apply
# Inspect:  nix profile list; nix flake metadata path:$HOME/.dotfiles/nix
# Check:    scripts/check_nix_flake.sh [--build]           before pushing; CI runs it
#           (.github/workflows/nix.yml): evaluation without warnings on every
#           system, every set from the binary cache, the Linux set builds
#
# The list is packages.nix, curated, not dumped: packages go in by hand, each
# with a comment saying why it is here and when, like the Brewfile. A package
# installed ad hoc with `nix profile add nixpkgs#foo` is unpinned (it follows
# whatever the registry resolves that day) and invisible to other machines;
# move it into that list. slack-cli.nix, vobsub2srt.nix, neovim.nix and
# tmux.nix build the four packages nixpkgs cannot supply as they are;
# fish.nix takes fish from a newer nixpkgs commit.
#
#   common ---+--> + linux  -> packages.{x86_64,aarch64}-linux.default
#             +--> + darwin -> packages.aarch64-darwin.default
#
# Almost everything lives in `common`, so Linux boxes and Macs stay nearly
# identical; the per-OS lists hold only the exceptions.
#
# Gotchas:
# - Always address this flake as `path:...`. A bare path inside a git repo
#   becomes a git+file flake: untracked files are invisible to it (a new
#   file does not exist until `git add`) and the whole repo is copied to the
#   store on every evaluation.
# - The profile entry is named after this directory (`nix`), not after the
#   buildEnv. `nix profile upgrade <wrong name>` only warns "does not match
#   any packages" and exits 0, so a typo there silently upgrades nothing.
# - Apple Silicon only on macOS (Homebrew there lived in /opt/homebrew); add
#   x86_64-darwin to `systems` for an Intel Mac.
{
  description = "dotfiles: curated CLI packages for Linux and macOS, pinned by flake.lock";

  # nixpkgs-<release>, not nixos-<release>: it advances on package builds for
  # Linux and macOS, where nixos-* waits on NixOS tests alone. A release stops
  # getting backports a month after the next one, and `nix flake update` never
  # crosses releases: change the name here by hand (27.05 is next).
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.11";

  # fish alone comes from this nixpkgs commit (nix/fish.nix says why and how
  # to bump it). A commit, not a branch, so `nix flake update` leaves it be.
  inputs.nixpkgs-fish.url = "github:NixOS/nixpkgs/d72392a679250bb328038bec84c2feb86873df5b";

  outputs = { self, nixpkgs, nixpkgs-fish }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      # One buildEnv rather than one profile entry per package, so the whole
      # set installs, upgrades and rolls back as a unit.
      packages = forAllSystems (system:
        let
          # Free software only, apart from the names listed here: each needs a
          # reason, and none is built by cache.nixos.org (Hydra skips unfree),
          # so every machine compiles it after each lock bump.
          #   terraform -- BUSL since 1.6; the infra in app_backend/deploy_scripts
          #                is Terraform (~4.5 min to build on an 8-CPU VM)
          #   vagrant   -- BUSL since 2.3.8; Mac only, see darwin in packages.nix
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) [ "terraform" "vagrant" ];
          };

          slack-cli = import ./slack-cli.nix { inherit pkgs system; };
          vobsub2srt = import ./vobsub2srt.nix { inherit pkgs; };
          fish = import ./fish.nix { inherit pkgs system nixpkgs-fish; };
          neovim = import ./neovim.nix { inherit pkgs system; };
          tmux = import ./tmux.nix { inherit pkgs; };
          inherit (import ./packages.nix { inherit pkgs slack-cli vobsub2srt fish neovim tmux; }) common linux darwin;
        in
        {
          # On their own for CI (.github/workflows/configs.yml, tests.yml),
          # which needs these three without the rest of the set.
          inherit fish neovim tmux;
          default = pkgs.buildEnv {
            name = "dotfiles-packages";
            extraOutputsToInstall = [ "man" ];
            paths = common ++ (if pkgs.stdenv.hostPlatform.isDarwin then darwin else linux);
          };
        });
    };
}
