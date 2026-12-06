# shellcheck shell=bash
#
# What nas_pget.sh and nas_pget_dir.sh share: their arguments checked, lftp
# run against the NAS over parallel ssh connections, and the block layout.
#
#   nas_start "$@" || usage   -> nas_url, remote_path, dest_dir, nas_block,
#                                nas_one_block_below
#   nas_lftp "find -l $(nas_quote "$remote_path")"

nas_mib=1048576
# nas_pget.sh's first block, the file's end; a file whose rest would be under
# an eighth of a block comes in that one block from its start instead.
nas_tail=$((16 * nas_mib))

# nas_start <url> [dest_dir]: check the arguments and the environment; set
# nas_url (with a password, "dummy", that is never used: ssh authenticates
# with the key, and without one lftp logs in anonymously as the local user),
# remote_path, dest_dir and nas_block. Wrong arguments: return 2; anything
# else wrong: say so on stderr and exit 1.
nas_start() {
  [ $# -ge 1 ] && [ $# -le 2 ] || return 2
  [[ $1 =~ ^sftp://([^/@]+)@([^/@]+)(/.*[^/])$ ]] || {
    echo "not a URL of the form sftp://user@host[:port]/share/path, got: ${1%%://*}://..." >&2
    exit 1
  }
  local login=${BASH_REMATCH[1]}
  nas_url=sftp://$login@${BASH_REMATCH[2]}
  [[ $login == *:* ]] || nas_url=sftp://$login:dummy@${BASH_REMATCH[2]}
  # shellcheck disable=SC2034 # for the caller
  remote_path=${BASH_REMATCH[3]}
  dest_dir=${2:-.}
  local block_mb=${NAS_PGET_BLOCK_MB:-200}
  [[ $block_mb =~ ^[1-9][0-9]*$ ]] || {
    echo "NAS_PGET_BLOCK_MB must be a whole number of MiB, got: $block_mb" >&2
    exit 1
  }
  nas_block=$((block_mb * nas_mib))
  nas_one_block_below=$((nas_tail + nas_block / 8))
  command -v lftp >/dev/null || {
    echo "lftp not found: it is in nix/packages.nix, see README.md for the nix profile setup" >&2
    exit 1
  }
  [ -d "$dest_dir" ] || {
    echo "dest_dir does not exist: $dest_dir" >&2
    exit 1
  }
}

# nas_one_block <size>: whether nas_pget.sh fetches a file of that size in a
# single block.
nas_one_block() {
  [ "$1" -lt "$nas_one_block_below" ]
}

# nas_quote <path>: the path as one lftp argument. Use it with find, get,
# pget and mirror; cls takes its argument as a glob, and a backslash does not
# escape one in a folder's name.
nas_quote() {
  local s=${1//\\/\\\\}
  s=${s//\"/\\\"}
  printf '"%s"' "$s"
}

# nas_lftp <command>: run one lftp command against $nas_url.
# ControlMaster must be off: with one set for the host in ~/.ssh/local_config,
# every connection would ride a single multiplexed TCP connection, and on the
# lossy path throughput comes from the count of TCP flows. BatchMode makes a
# missing key fail at once instead of hanging on a password prompt.
# lftp -e separates commands with ';', not newlines. max-retries 0 means
# unlimited: a dying connection reconnects until its transfer is done.
nas_lftp() {
  local ssh='ssh -a -x -o ControlMaster=no -o ControlPath=none -o BatchMode=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=4'
  lftp -e "set sftp:connect-program '$ssh'; set cmd:fail-exit yes; set net:connection-limit 0; set net:timeout 120; set net:max-retries 0; set net:reconnect-interval-base 5; set net:reconnect-interval-max 30; $1; quit" "$nas_url"
}
