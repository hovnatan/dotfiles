#!/usr/bin/env bash
#
# check_nix_flake.sh -- the checks CI runs on nix/ (.github/workflows/nix.yml).
# Run it before pushing a change under nix/ (the list, the flake or its lock): `dotup`
# applies that flake on every machine, so a mistake here breaks all of them.
#
#   1. evaluate    every system's package set (nix flake check --all-systems),
#                  failing on any evaluation warning (deprecated attributes)
#   2. substitute  every system's set must come from cache.nixos.org, apart
#                  from the known trivial local builds (LOCAL_OK): anything
#                  else in `nix build --dry-run`'s "will be built" list means
#                  a Mac or VM would compile it at dotup time (a lock bump
#                  outrunning the cache, or an override that changes a hash).
#                  The dry-run targets an empty throwaway store, so a machine
#                  that already built something answers like a fresh one
#                  (~25 s and ~600 MB of temp disk, removed on exit)
#   3. build       (--build) this machine's set: buildEnv only notices two
#                  packages installing the same file when it actually builds
#
# Usage: scripts/check_nix_flake.sh [--build]      (exit 0 = all passed)

set -uo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
FLAKE="path:$REPO/nix"
SYSTEMS=(x86_64-linux aarch64-linux aarch64-darwin)
# Local builds that are allowed at dotup time. Wrappers and symlink farms,
# never compiles: the buildEnv itself and its builder script,
# hunspell.withDicts, nodejs (a wrapper around the substituted nodejs-slim),
# azure-cli-extensions (the extension dir) and zathura-with-plugins (lndir of
# zathura and its plugins plus a makeWrapper script). One real build, accepted on
# purpose: azure-cli.withExtensions re-runs the azure-cli Python package build
# and its `az self-test`, ~80s on an M-series Mac, no C compiles
# (2026-09-23, nix/packages.nix). And terraform, unfree so never in the cache: a
# Go build of ~4.5 min on an 8-CPU VM, after each lock bump (2026-09-23).
# Hydra skips everything only an unfree package needs, so terraform's two
# fixed-output fetches come along: its `source` (the GitHub tarball; that
# generic name is what fetchFromGitHub gives any source) and its vendored
# `-go-modules`, both hash-pinned downloads, not compiles.
# And vagrant (Mac only), unfree for the same reason: with it comes its whole
# gem closure, ~50 derivations - `.gem` and vagrant-spec-<rev> downloads, the
# Gemfile/Gemfile.lock text, a `ruby3.x-<gem>` build per gem (a few compile
# small C extensions) - 59 s in all on an M-series Mac (2026-10-05). They
# match by shape, not name, so a lock bump that changes the gem set passes;
# the cost is that a ruby3.x- package added later would slip past this check.
# And slack-cli, Slack's release binary (not in nixpkgs, nix/slack-cli.nix): the
# hash-pinned tarball download and an install that copies one file
# (2026-10-25).
# And mpv (Mac only): mpv-with-scripts, a makeWrapper script over the
# substituted mpv (allowSubstitutes = false in nixpkgs), and lua-5.2.4-env,
# the symlink farm of the Lua its wrapper points at; 7 s for the whole set
# on an M-series Mac (2026-11-23).
# And vobsub2srt-with-tessdata (Mac only): a symlink farm and a makeWrapper
# script over the substituted vobsub2srt (nix/vobsub2srt.nix), 1 s (2026-11-25).
# And neovim-bin, Neovim's release binary (nix/neovim.nix): the hash-pinned
# tarball download and an install that copies it, patching the ELF headers on
# Linux (2026-12-14).
# And tmux (nix/tmux.nix), nixpkgs' package compiled from a newer release's
# source: 21 s on an M-series Mac (2026-12-14).
# And rex-extrakto (nix/rex-extrakto.nix), not in nixpkgs: a Rust build of
# three small helpers with the substituted toolchain, and before it the
# hash-pinned download of its crates (-vendor-staging) and their unpacking
# (-vendor), 18 s in all on an M-series Mac. nixpkgs' crate fetcher brings its
# own tools, none a compile: two Python scripts (fetch-cargo-vendor-util,
# replace-workspace-values), the lint each is written through (pythoncheck.sh)
# and the symlink farm of the Python that runs them (python3-<version>-env)
# (2026-12-15).
# Extend only with a derivation you have checked is trivial, or say here what
# it costs.
LOCAL_OK='^(dotfiles-packages|neovim-bin-[0-9.]+|nvim-(linux|macos)-[a-z0-9_]+\.tar\.gz|tmux-[0-9.]+[a-z]?|rex-extrakto-[0-9.]+-unstable-[0-9-]+(-vendor(-staging)?)?|fetch-cargo-vendor-util|replace-workspace-values|pythoncheck\.sh|python3-[0-9.]+-env|slack-cli-[0-9.]+|slack_cli_[0-9.]+_(linux|macOS)_[a-z0-9]+\.tar\.gz|builder\.pl|hunspell-with-dicts-[0-9.]+|nodejs-[0-9.]+|azure-cli-extensions|zathura-with-plugins-[0-9.]+|mpv-with-scripts-[0-9.]+|vobsub2srt-with-tessdata|lua-[0-9.]+-env|python3\.[0-9]+-azure-cli-[0-9.]+|terraform-[0-9.]+(-go-modules)?|source|vagrant-[0-9.]+|vagrant-spec-[0-9a-f]+|ruby3\.[0-9]+-.+|.+\.gem|Gemfile(\.lock)?|gemfile-and-lockfile)$'

build=0
case "${1:-}" in
  --build) build=1 ;;
  "") ;;
  *)
    echo "usage: $0 [--build]" >&2
    exit 2
    ;;
esac

command -v nix >/dev/null || {
  echo "check_nix_flake.sh: nix not on PATH (see README.md \"Nix packages\")" >&2
  exit 1
}

failures=0
log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*"; }
fail() {
  log "FAIL $*"
  failures=$((failures + 1))
}
err=$(mktemp)
# The throwaway store for step 2. Its path must have no symlinked parent
# (macOS $TMPDIR is under the /var -> /private/var link), and store paths are
# read-only, so removal needs write permission back first.
store=$(cd "$(mktemp -d)" && pwd -P)/store
trap 'rm -f "$err"; chmod -R u+w "${store%/store}" 2>/dev/null; rm -rf "${store%/store}"' EXIT

# --- 1. evaluate --------------------------------------------------------------

log "evaluate: nix flake check --all-systems --no-build"
if ! nix flake check --all-systems --no-build "$FLAKE" 2>"$err"; then
  cat "$err" >&2
  fail "flake check"
elif grep -i 'warning' "$err"; then
  fail "evaluation warnings (above): fix them before they turn into errors"
else
  log "PASS evaluate: ${SYSTEMS[*]}"
fi

# --- 2. substitute ------------------------------------------------------------

for system in "${SYSTEMS[@]}"; do
  if ! nix build --dry-run --no-link --store "$store" "$FLAKE#packages.$system.default" 2>"$err"; then
    cat "$err" >&2
    fail "$system: dry-run build"
    continue
  fi
  # "these N derivations will be built:" then one indented .drv per line;
  # reduced to derivation names (the part after the hash, without .drv).
  # The `;` before `}` is for BSD sed, which rejects the block without it; a
  # sed error must fail the check, or an empty list reads as "all cached".
  if ! local_builds=$(sed -n '/will be built:$/,/^[^ ]/{s|^  /nix/store/[a-z0-9]*-\(.*\)\.drv$|\1|p;}' "$err"); then
    fail "$system: could not parse the dry-run's 'will be built' list"
    continue
  fi
  unexpected=$(grep -vE "$LOCAL_OK" <<<"$local_builds" | grep -v '^$')
  fetched=$(grep -o 'these [0-9]* paths will be fetched[^)]*)' "$err")
  if [ -n "$unexpected" ]; then
    fail "$system: would compile locally (not in cache.nixos.org): $(tr '\n' ' ' <<<"$unexpected")"
  else
    log "PASS substitute $system: ${fetched:-nothing to fetch}; local: $(tr '\n' ' ' <<<"$local_builds")"
  fi
done

# --- 3. build -----------------------------------------------------------------

if [ "$build" -eq 1 ]; then
  system=$(nix eval --impure --raw --expr builtins.currentSystem)
  log "build: packages.$system.default"
  if out=$(nix build --no-link --print-out-paths "$FLAKE#packages.$system.default" 2>"$err"); then
    log "PASS build $system: $out"
  else
    cat "$err" >&2
    fail "build $system (two packages installing the same file show as 'conflicting subpath' above)"
  fi
fi

log "$([ "$failures" -eq 0 ] && echo "all checks passed" || echo "$failures check(s) failed")"
exit $((failures > 0))
