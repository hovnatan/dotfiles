#!/usr/bin/env bash
#
# Copies, not links: in the profile a bundle is links into /nix, a volume
# mounted nobrowse, and Spotlight indexes nothing there and follows no link
# into it.

set -euo pipefail

[ "$(uname)" = "Darwin" ] || {
  echo "nix_apps.sh: macOS only" >&2
  exit 1
}

# shellcheck source=scripts/lib/event_log.sh
. "$(dirname "$0")/../lib/event_log.sh"
event_log_start nix_apps

src="$HOME/.nix-profile/Applications"
dst="$HOME/Applications/Nix Apps"
# Nix's rsync 3, part of the same set: Apple's /usr/bin/rsync is openrsync.
rsync="$HOME/.nix-profile/bin/rsync"

if [ ! -d "$src" ]; then
  if [ -d "$dst" ]; then
    rm -rf "$dst"
    log "removed $dst: the Nix profile has no apps"
  else
    log "nothing to do: the Nix profile has no apps"
  fi
  exit 0
fi

[ -x "$rsync" ] || {
  echo "nix_apps.sh: $rsync is missing; apply the Nix set first (nix/flake.nix lists rsync)" >&2
  exit 1
}

mkdir -p "$dst"
# The store's files are read-only; u+w lets the next run replace them.
changes=$("$rsync" -rLp --checksum --delete --chmod=u+w --itemize-changes "$src/" "$dst/")
if [ -z "$changes" ]; then
  log "unchanged: $dst"
else
  while IFS= read -r line; do
    log "$line"
  done <<<"$changes"
  log "updated: $dst"
fi
