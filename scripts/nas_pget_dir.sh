#!/usr/bin/env bash
#
# nas_pget_dir.sh -- pull a folder from the home NAS over sftp, its large files
# each the way nas_pget.sh pulls one: fast on the lossy long-haul path, in
# file order so it can be watched while it arrives.
#
#   ~/.dotfiles/scripts/nas_pget_dir.sh 'sftp://user@host:port/share/folder' [dest_dir]
#
# The folder lands as <dest_dir>/<folder>, its subfolders kept. Quote the URL,
# spaces and all, and do not percent-encode it. Run the same command again to
# carry on after an interruption.
#
#   1. one listing of the whole folder
#   2. the files nas_pget.sh would fetch in a single block (under 41 MiB at
#      its default block size), in one lftp mirror, 16 at a time: each is a
#      single TCP flow, so the count of flows comes from the count of files
#   3. the rest one after another, in path order, by nas_pget.sh, which
#      splits each over 16 flows and fetches its end first
#
# Requires: lftp (nix/packages.nix), key-based ssh auth to the NAS.

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
args=("$@")
while [[ ${args[0]:-} == */ ]]; do args[0]=${args[0]%/}; done
# shellcheck source=scripts/lib/nas_lftp.sh
. "$here/lib/nas_lftp.sh"
nas_start "${args[@]}" || {
  echo "usage: $0 'sftp://user@host[:port]/share/folder' [dest_dir]" >&2
  exit 2
}

# shellcheck source=scripts/lib/event_log.sh
. "$here/lib/event_log.sh"
event_log_start nas_pget_dir

cd "$dest_dir"
name=${remote_path##*/}
mib=$nas_mib

# find -l lines: perms owner/group size date time path, the path absolute.
listing=$(nas_lftp "find -l $(nas_quote "$remote_path")") \
  || die "lftp could not list $remote_path on the NAS"
[[ $listing == d* ]] \
  || die "$remote_path on the NAS is not a folder: fetch a file with nas_pget.sh"

small_bytes=0 big_bytes=0 big_count=0 big=
while IFS= read -r line; do
  [[ $line == *" $remote_path/"* ]] || die "lftp listed what is not under $remote_path: $line"
  case $line in
    d*) continue ;;
    -*) ;;
    *) die "not a file or folder, which this script does not copy: $line" ;;
  esac
  read -r _ _ size _ <<<"$line"
  [[ $size =~ ^[0-9]+$ ]] || die "no size in lftp's listing line: $line"
  if nas_one_block "$size"; then
    small_bytes=$((small_bytes + size))
  else
    big_count=$((big_count + 1)) big_bytes=$((big_bytes + size))
    big+=${line#*" $remote_path/"}$'\n'
  fi
done <<<"$listing"

log "$remote_path -> $PWD/$name: $((small_bytes / mib)) MiB in one-block files," \
  "$((big_bytes / mib)) MiB in $big_count larger"
log "the one-block files, 16 at a time"
nas_lftp "mirror -c --parallel=16 --size-range=0-$((nas_one_block_below - 1)) $(nas_quote "$remote_path") $(nas_quote "$name")" \
  || die "lftp failed copying the one-block files: run the same command again to carry on"

n=0
while IFS= read -r rel; do
  n=$((n + 1))
  log "[$n/$big_count] $rel"
  sub=$name/$(dirname "$rel")
  mkdir -p "$sub"
  "$here/nas_pget.sh" "$nas_url$remote_path/$rel" "$sub" </dev/null \
    || die "nas_pget.sh failed on $rel: run the same command again to carry on"
done < <(printf '%s' "$big" | LC_ALL=C sort)
log "done: $PWD/$name"
