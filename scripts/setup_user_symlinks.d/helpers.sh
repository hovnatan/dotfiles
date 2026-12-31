# shellcheck shell=bash
#
# helpers.sh -- what the other parts of setup_user_symlinks.sh share.

# shellcheck source=scripts/lib/private_repos.sh
. ~/.dotfiles/scripts/lib/private_repos.sh

warn() {
  echo -e "\033[33mwarning: $*\033[0m" >&2
  # shellcheck disable=SC2034 # setup_user_symlinks.sh reads it at the end
  failed=1
}

# Not `hostname` on a Mac, which can be a generic "Mac".
private_machine_name() {
  if [ "$(uname)" = Darwin ]; then
    scutil --get LocalHostName
  else
    hostname -s
  fi
}
machine=$(private_machine_name)

earlier_repo_with() {
  local repo=$1 path=$2 earlier
  for earlier in ~/.dotfiles "${PRIVATE_REPOS[@]}"; do
    [ "$earlier" != "$repo" ] || return 1
    if [ -e "$earlier/home/$path" ] || [ -e "$earlier/machines/$machine/home/$path" ]; then
      echo "$earlier"
      return
    fi
  done
  return 1
}

# -n, as without it a re-run would follow the link and drop a second one
# inside the repo. Even so ln would drop the link inside a real directory of
# that name.
link_dir() {
  local source=$1 link=$2 advice=$3
  if [ -d "$link" ] && [ ! -L "$link" ] && ! rmdir "$link" 2>/dev/null; then
    warn "$link is a real directory, not a symlink; $advice"
    return 1
  fi
  if ! mkdir -p "$(dirname "$link")" || ! ln -sfn "$source" "$link"; then
    warn "could not link $link (message above)"
    return 1
  fi
}

link_file() {
  local source=$1 link=$2 advice=$3
  if [ -e "$link" ] && [ ! -L "$link" ]; then
    warn "$link is a real file, not a symlink; $advice"
    return 1
  fi
  if ! mkdir -p "$(dirname "$link")" || ! ln -sfn "$source" "$link"; then
    warn "could not link $link (message above)"
    return 1
  fi
}
