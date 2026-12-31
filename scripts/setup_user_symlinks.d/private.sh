# shellcheck shell=bash
#
# private.sh -- setup_user_symlinks.sh's part for the private companion repos
# (scripts/lib/private_repos.sh lists them): what each one links in when it is
# cloned. A machine without a clone goes without what that one carries.
#
#   <repo>/home/.config/<dir>/      -> ~/.config/<dir>, whole
#   <repo>/home/<path>              -> ~/<path>, file by file
#   <repo>/home/.agents/skills/     linked by skills.sh
#   <repo>/machines/<name>/home/    the same two, for one machine only; its
#                                   ~/.config/<dir> replaces the repo's shared one
#
# Two repos that hold the same path are a mistake: the first keeps it.
link_private_config() {
  local repo=$1 home=$2 d name holder
  for d in "$home"/.config/*/; do
    [ -d "$d" ] || continue
    name=$(basename "$d")
    if holder=$(earlier_repo_with "$repo" ".config/$name"); then
      warn "${d%/} is not linked, as $holder has that directory too; keep one and re-run"
      continue
    fi
    link_dir "${d%/}" ~/.config/"$name" "move its contents into $repo and re-run"
  done
}

link_private_files() {
  local repo=$1 home=$2 f holder
  while IFS= read -r -d '' f; do
    if holder=$(earlier_repo_with "$repo" "${f#"$home"/}"); then
      warn "$f is not linked, as $holder has that file too; keep one and re-run"
      continue
    fi
    link_file "$f" ~/"${f#"$home"/}" "merge it into $f, delete it and re-run"
  done < <(find "$home" \( -path "$home/.config" -o -path "$home/.agents/skills" -o -name .DS_Store \) -prune -o -type f -print0)
}

machine_found=
for repo in "${PRIVATE_REPOS[@]}"; do
  if [ ! -d "$repo" ]; then
    echo "$repo not cloned (optional)"
    continue
  fi
  # shellcheck disable=SC2154 # helpers.sh sets machine
  for private_home in "$repo/home" "$repo/machines/$machine/home"; do
    [ -d "$private_home" ] || continue
    [ "$private_home" = "$repo/home" ] || machine_found=1
    link_private_config "$repo" "$private_home"
    link_private_files "$repo" "$private_home"
  done
done
[ -n "$machine_found" ] || echo "no private repo has files for this machine (machines/$machine/home)"

# nvim wants the name to end in .utf-8.add; its compiled .spl lands next to this
# link, outside every repo.
if [ -f ~/.dotfiles-private/home/.hunspell_en_US ]; then
  link_file ~/.dotfiles-private/home/.hunspell_en_US ~/.local/share/nvim/spell/en.utf-8.add \
    "append its words to ~/.dotfiles-private/home/.hunspell_en_US, delete it and re-run"
fi
