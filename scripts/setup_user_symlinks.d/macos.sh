# shellcheck shell=bash
#
# macos.sh -- setup_user_symlinks.sh's part for a Mac: mpv, Hammerspoon,
# the launch agents, system settings and Zathura.app. Nothing on Linux.

# load_agent <label>: (re)load a launch agent linked in ~/Library/LaunchAgents.
# bootout returns before the old process has exited, and a bootstrap until then
# fails with "5: Input/output error", leaving the agent unloaded.
load_agent() {
  local agent
  agent="gui/$(id -u)/$1"
  if launchctl print "$agent" >/dev/null 2>&1; then
    launchctl bootout "$agent"
    for _ in $(seq 100); do
      launchctl print "$agent" >/dev/null 2>&1 || break
      sleep 0.1
    done
  fi
  launchctl bootstrap "${agent%/*}" ~/Library/LaunchAgents/"$1".plist \
    || warn "launch agent $1 is not loaded (launchctl, above); re-run scripts/setup_user_symlinks.sh"
}

# macOS only
if [ "$(uname)" = "Darwin" ]; then
  # mpv (nix/flake.nix). ~/.config/mpv is a real directory, not a link into
  # the repo: mpv writes its watch-later files there.
  link_file ~/.dotfiles/home/.config/mpv/mpv.conf ~/.config/mpv/mpv.conf "move it aside and re-run"
  link_file ~/.dotfiles/home/.config/mpv/input.conf ~/.config/mpv/input.conf "move it aside and re-run"
  link_dir ~/.dotfiles/home/.config/mpv/scripts ~/.config/mpv/scripts "move it aside and re-run"
  link_dir ~/.dotfiles/home/.config/mpv/shaders ~/.config/mpv/shaders "move it aside and re-run"

  # IINA's config used to live in this repo (removed 2026-11-23, mpv took its
  # place); drop the link left dangling.
  if [ -L ~/.config/iina ] && [ ! -e ~/.config/iina ]; then
    rm ~/.config/iina
  fi

  # colima's config used to live in this repo (removed 2026-10-07, colima
  # unused); drop the link left dangling rather than let colima trip on it.
  if [ -L ~/.colima/default/colima.yaml ] && [ ! -e ~/.colima/default/colima.yaml ]; then
    rm ~/.colima/default/colima.yaml
  fi

  link_dir ~/.dotfiles/home/.hammerspoon ~/.hammerspoon "move it aside and re-run"
  # Machine-private Hammerspoon settings (Chrome profiles, work URLs) stay out
  # of this repo: ~/.dotfiles-private/machines/<name>/ links them in, like
  # ~/.ssh/local_config (private.sh). The link is git-ignored; init.lua simply requires "local_hammerspoon", since
  # Hammerspoon already searches ~/.hammerspoon/?.lua.

  # Hammerspoon's native modules: the Liquid Glass backdrop of panel.lua (HUD
  # and Picker) and the SF Symbols of the HUD's Rail. Built into
  # ~/.local/share/hammerspoon/site/lib/ (already on Hammerspoon's default
  # package.cpath).
  ~/.dotfiles/scripts/macos/build_hs_modules.sh >/dev/null \
    || warn "Hammerspoon's native modules did not build (scripts/macos/build_hs_modules.sh)"

  # windowd (https://github.com/hovnatan/windowd): the daemon the HUD, Cmd-Tab
  # and the Dock walk ask for every app's windows
  # (home/.hammerspoon/windowd.lua). Installed where it is not yet, and left
  # alone where it is: its install.sh asks for a signing passphrase on the
  # terminal, too much for every run of this script. A newer one is
  # installed by hand, with the same arguments (--dwell 2: a window counts
  # as used after 2 s of focus):
  #   git -C ~/work/windowd pull && ~/work/windowd/install.sh --dwell 2 --log
  windowd_dir=~/work/windowd
  if [ ! -x ~/.local/bin/windowd ] || [ ! -f ~/Library/LaunchAgents/com.hovnatan.windowd.plist ]; then
    if [ ! -d "$windowd_dir" ] && ! git clone https://github.com/hovnatan/windowd "$windowd_dir"; then
      warn "windowd could not be cloned to $windowd_dir, so the HUD, Cmd-Tab and the Dock walk have no windows to show"
    elif ! "$windowd_dir"/install.sh --dwell 2 --log; then
      warn "windowd is not installed, so the HUD, Cmd-Tab and the Dock walk have no windows to show:
       run $windowd_dir/install.sh --dwell 2 --log in a terminal window (it asks for a passphrase)"
    fi
  fi

  # Login key remaps (caps lock -> ctrl, PC menu key -> right option)
  mkdir -p ~/Library/LaunchAgents
  keyremap_label=com.hovnatan.keyremap
  ln -sf ~/.dotfiles/home/Library/LaunchAgents/"$keyremap_label".plist ~/Library/LaunchAgents/
  load_agent "$keyremap_label"

  # Recurring tasks (scripts/periodic.sh): hourly, and at load, so this
  # install runs whatever is overdue. Reloaded every install, which picks
  # up an edited plist.
  periodic_label=com.hovnatan.periodic
  ln -sf ~/.dotfiles/home/Library/LaunchAgents/"$periodic_label".plist ~/Library/LaunchAgents/
  load_agent "$periodic_label"

  # What a closed Rex block left running ends with it
  # (home/.config/rex/reap-listen.sh, which waits while no Rex server runs).
  # Reloaded every install, which picks up an edited script. Not without
  # rex: launchd would start a listener that fails, over and over.
  rex_reap_label=com.hovnatan.rex-reap
  if [ -x /opt/homebrew/bin/rex ]; then
    ln -sf ~/.dotfiles/home/Library/LaunchAgents/"$rex_reap_label".plist ~/Library/LaunchAgents/
    load_agent "$rex_reap_label"
  else
    warn "Rex is not installed yet (cask rex-app in the Brewfile), so nothing ends what its closed blocks leave running:
       brew bundle --file ~/.dotfiles/Brewfile, then re-run scripts/setup_user_symlinks.sh"
  fi

  # D-Bus session bus, over which scripts/appearance.sh recolours the zathura
  # windows that are open (scripts/macos/dbus_session.sh). Started only if
  # it does not run: zathura joins the bus once, at its start, so a restart
  # would cut every open window off from it.
  dbus_label=com.hovnatan.dbus-session
  ln -sf ~/.dotfiles/home/Library/LaunchAgents/"$dbus_label".plist ~/Library/LaunchAgents/
  if [ ! -x ~/.nix-profile/bin/dbus-daemon ]; then
    warn "dbus is not installed yet, so open zathura windows will not follow light/dark:
       nix profile upgrade nix (dotup does it after this script), then re-run scripts/setup_user_symlinks.sh"
  elif ! launchctl print "gui/$(id -u)/$dbus_label" 2>/dev/null | grep -q 'state = running'; then
    load_agent "$dbus_label"
    for _ in $(seq 50); do
      [ -S ~/.cache/bus ] && break
      sleep 0.1
    done
    [ -S ~/.cache/bus ] || warn "the D-Bus session bus did not come up at ~/.cache/bus; see the newest ~/.dotfiles/.logs/*_dbus_session/events.log"
  fi

  # Preview markup colors (magenta annotations for LLM screenshot review) are
  # not applied here: the script has to quit Preview, which declines with
  # open documents, and a warning on every run whenever Preview was open cost
  # more than the colors are worth. Run it by hand when wanted:
  #   ~/.dotfiles/scripts/macos/setup_preview_markup.sh

  # Keyboard navigation (System Settings > Keyboard): Tab moves focus to
  # every button in a dialog and Space presses it, not only Return (default
  # button) and Esc (Cancel). E.g. a three-button dialog: Tab, Tab, Space
  # reaches the third button without the mouse. Apps launched afterwards
  # pick it up; restart the ones already running.
  defaults write -g AppleKeyboardUIMode -int 2

  # Ctrl+Return is Claude Code's "send queued prompt now" (chat:sendNow), but
  # macOS binds it system-wide to "Show contextual menu" (symbolic hotkey 159,
  # System Settings > Keyboard > Keyboard Shortcuts > Keyboard), so the key
  # opened the terminal's context menu and never reached the program. Disable
  # that shortcut; parameters keep the stock key (65535 = no char, 36 = Return,
  # 262144 = ctrl) so re-enabling it in System Settings restores it as it was.
  # activateSettings applies it to the running session without a re-login.
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 159 \
    '<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>36</integer><integer>262144</integer></array><key>type</key><string>standard</string></dict></dict>'
  /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u \
    || warn "activateSettings failed; log out and back in for the Ctrl+Return shortcut change"

  # Cmd-J / Cmd-K in Chrome: previous / next tab, as they are the previous /
  # next tmux window in Ghostty (home/.config/ghostty/config). macOS App
  # Shortcuts, which go by the menu item's title (@ is Cmd, ^ is Ctrl), so
  # they hold for Chrome's English menus only. "Jump to Selection" had Cmd-J
  # and its menu comes before Tab, so it moves to Ctrl-Cmd-J. They take the
  # place of Ctrl-Tab / Ctrl-Shift-Tab on the two menu items. Chrome reads
  # them as it starts: restart one that is running. To undo:
  #   defaults delete com.google.Chrome NSUserKeyEquivalents
  defaults write com.google.Chrome NSUserKeyEquivalents -dict-add \
    "Select Previous Tab" "@j" "Select Next Tab" "@k" "Jump to Selection" "@^j"

  # The apps Homerow shows no labels in; its shortcuts do not reach them
  # either (3.0.0). The whole list is written: add an app here, as one added
  # in Homerow's settings lasts until the next install.
  # If a running Homerow does not follow, restart it.
  defaults write com.superultra.Homerow disabled-bundle-paths -array \
    /Applications/iTerm.app /Applications/Rex.app /Applications/AltTab.app /Applications/Ghostty.app

  # iTerm2's profile used to live in this repo (removed 2026-11-10, Ghostty
  # only); drop the link left dangling. The com.googlecode.iterm2 defaults it
  # wrote stay until iTerm2 itself is uninstalled.
  iterm_profile="$HOME/Library/Application Support/iTerm2/DynamicProfiles/dotfiles.json"
  if [ -L "$iterm_profile" ] && [ ! -e "$iterm_profile" ]; then
    rm "$iterm_profile"
  fi

  # ~/Applications/Zathura.app: Finder/"Open With" front end for the Nix
  # zathura (the script says why not homebrew-zathura's). Rebuilt each run,
  # about a second, so the app follows the script.
  ~/.dotfiles/scripts/macos/build_zathura_app.sh >/dev/null \
    || warn "Zathura.app build failed (scripts/macos/build_zathura_app.sh)"

fi
