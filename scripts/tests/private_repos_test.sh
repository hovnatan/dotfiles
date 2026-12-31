#!/usr/bin/env bash
# private_repos_test.sh -- the installer's skills.sh and private.sh
# (scripts/setup_user_symlinks.d/) in a throwaway HOME: the skills of every repo
# linked for every agent, each private repo's files linked, those of a repo that
# is not cloned missed without a warning, and what is not the installer's left
# alone.
set -uo pipefail

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
WORK=$(mktemp -d)
trap drop_work EXIT
H=$WORK/home
PUBLIC=$H/.dotfiles/home/.agents/skills
PERSONAL=$H/.dotfiles-private
WORK_REPO=$H/.hov-bq-dotfiles
PRIVATE=$PERSONAL/home/.agents/skills
mkdir -p "$WORK/bin"
cat >"$WORK/bin/agentsview" <<'STUB'
#!/bin/sh
for folder in .claude .agents; do
  mkdir -p "$HOME/$folder/skills/agentsview-finding-history"
  echo mine >"$HOME/$folder/skills/agentsview-finding-history/SKILL.md"
done
STUB
for tool in scutil hostname; do printf '#!/bin/sh\necho box\n' >"$WORK/bin/$tool"; done
chmod +x "$WORK"/bin/*

skill() { mkdir -p "$1" && echo "# ${1##*/}" >"$1/SKILL.md"; }
fresh() {
  rm -rf "$H"
  mkdir -p "$H/.dotfiles"
  ln -s "$REPO/scripts" "$H/.dotfiles/scripts"
  skill "$PUBLIC/pushover"
  skill "$PRIVATE/nas"
}
install_skills() { install_part skills; }
install_part() {
  HOME="$H" PATH="$WORK/bin:/usr/bin:/bin" "$BASH" -c '
    failed=0
    . ~/.dotfiles/scripts/setup_user_symlinks.d/helpers.sh
    . ~/.dotfiles/scripts/setup_user_symlinks.d/"$1".sh
    exit "$failed"' _ "$1" >"$WORK/out" 2>&1
}
file() { mkdir -p "${1%/*}" && echo "$1" >"$1"; }
check() { # <what> <command>...
  local what=$1
  shift
  if "$@"; then pass "$what"; else fail "$what: $(
    cat "$WORK/out"
    ls -l "$H/.claude/skills" "$H/.agents/skills"
  )"; fi
}
links_to() { [ "$(readlink "$1")" = "$2" ]; }

fresh
install_skills
check "a first install succeeds" [ $? -eq 0 ]
for folder in .claude .agents; do
  check "$folder: the public skill" links_to "$H/$folder/skills/pushover" "$PUBLIC/pushover"
  check "$folder: the private skill" links_to "$H/$folder/skills/nas" "$PRIVATE/nas"
done
before=$(ls -lR "$H/.claude" "$H/.agents")
install_skills
check "a second one changes nothing" [ "$(ls -lR "$H/.claude" "$H/.agents")" = "$before" ]

fresh
skill "$PUBLIC/agentsview-finding-history"
mkdir "$H/.agents"
ln -s "$PUBLIC" "$H/.agents/skills"
install_skills
check "the old link to the public folder becomes a folder" [ ! -L "$H/.agents/skills" ]
check "the public repo holds its own skills alone" [ "$(ls "$PUBLIC")" = pushover ]
check "a tool's own skill is beside the links" [ -f "$H/.agents/skills/agentsview-finding-history/SKILL.md" ]

fresh
mkdir -p "$H/.claude/skills/synced"
ln -s "$PRIVATE/gone" "$H/.claude/skills/gone"
ln -s "$H/elsewhere" "$H/.claude/skills/foreign"
install_skills
check "a link to a skill that left goes" [ ! -L "$H/.claude/skills/gone" ]
check "a dead link of somebody else's stays" [ -L "$H/.claude/skills/foreign" ]
check "Claude Code's own folder stays" [ -d "$H/.claude/skills/synced" ]

fresh
skill "$PRIVATE/pushover"
install_skills
check "two skills of one name: a warning" [ $? -eq 1 ]
check "and the public one is linked" links_to "$H/.agents/skills/pushover" "$PUBLIC/pushover"

fresh
mkdir -p "$H/.agents" "$H/mine"
ln -s "$H/mine" "$H/.agents/skills"
install_skills
check "a folder linked elsewhere: a warning" [ $? -eq 1 ]
check "and no link is put in it" [ "$(ls "$H/mine")" = agentsview-finding-history ]

fresh
rm -rf "$PERSONAL"
install_skills
check "without the private repo it succeeds" [ $? -eq 0 ]
check "with the public skills" links_to "$H/.agents/skills/pushover" "$PUBLIC/pushover"

fresh
file "$PERSONAL/home/.config/pushover/token"
file "$PERSONAL/home/.hunspell_en_US"
file "$PERSONAL/home/.config/ntfy/topic"
file "$PERSONAL/machines/box/home/.config/ntfy/topic"
file "$PERSONAL/machines/other/home/.ssh/other"
file "$WORK_REPO/home/.ssh/local_config_work"
install_part private
check "private: the files of both repos are linked" [ $? -eq 0 ]
check "private: a config directory" links_to "$H/.config/pushover" "$PERSONAL/home/.config/pushover"
check "private: a file of the work repo" links_to "$H/.ssh/local_config_work" "$WORK_REPO/home/.ssh/local_config_work"
check "private: this machine's own replaces the shared one" links_to "$H/.config/ntfy" "$PERSONAL/machines/box/home/.config/ntfy"
check "private: another machine's is not linked" [ ! -e "$H/.ssh/other" ]
check "private: the word list is nvim's too" links_to "$H/.local/share/nvim/spell/en.utf-8.add" "$PERSONAL/home/.hunspell_en_US"
check "private: skills are left to skills.sh" [ ! -e "$H/.agents" ]

file "$WORK_REPO/home/.config/pushover/token"
file "$WORK_REPO/home/.hunspell_en_US"
install_part private
check "private: a path two repos hold: a warning" [ $? -eq 1 ]
check "private: and the first repo keeps the directory" links_to "$H/.config/pushover" "$PERSONAL/home/.config/pushover"
check "private: and the file" links_to "$H/.hunspell_en_US" "$PERSONAL/home/.hunspell_en_US"

fresh
OLD=$H/.hov-dotfiles-private
file "$OLD/home/.config/worklog/doc-id"
mkdir -p "$H/.config"
ln -s "$OLD/home/.config/worklog" "$H/.config/worklog"
git -C "$OLD" init -q
git -C "$OLD" remote add origin https://github.com/org/hov-dotfiles-private.git
install_part private
check "rename: it succeeds" [ $? -eq 0 ]
check "rename: the old clone is moved" [ ! -e "$OLD" ]
check "rename: its links follow" links_to "$H/.config/worklog" "$WORK_REPO/home/.config/worklog"
check "rename: and its origin" [ "$(git -C "$WORK_REPO" remote get-url origin)" = https://github.com/org/hov-bq-dotfiles.git ]
file "$OLD/kept"
install_part private
check "rename: two clones: a warning" [ $? -eq 1 ]
check "rename: and both stay" [ -f "$OLD/kept" ]

fresh
rm -rf "$PERSONAL"
install_part private
check "private: with no private repo at all it succeeds" [ $? -eq 0 ]

finish
