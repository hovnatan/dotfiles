# shellcheck shell=bash
# private_repos.sh -- the private companions of this repo, each optional.
#
#   ~/.dotfiles-private      personal
#   ~/.hov-dotfiles-private  work: anything naming an internal document or host;
#                            colleagues can read it
#
#   . "$(dirname "$0")/lib/private_repos.sh"
#   for repo in "${PRIVATE_REPOS[@]}"; do ...
# shellcheck disable=SC2034 # for the scripts that source this
PRIVATE_REPOS=(
  ~/.dotfiles-private
  ~/.hov-dotfiles-private
)
