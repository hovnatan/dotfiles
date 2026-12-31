# shellcheck shell=bash
#
#   . "$(dirname "$0")/lib/os_release.sh"
#   is_ubuntu && codename=$(os_release VERSION_CODENAME)

# os_release <key>: the value of that key in the box's /etc/os-release, empty
# when the file has no such key. A box without the file (macOS) fails.
os_release() {
  # shellcheck disable=SC1091  # the box's own file, not part of the repo
  (. /etc/os-release && echo "${!1:-}")
}

is_ubuntu() { [ -r /etc/os-release ] && [ "$(os_release ID)" = ubuntu ]; }
