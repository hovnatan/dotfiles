-- Machine-private settings (Chrome profiles, work URLs) are required as
-- "local_hammerspoon". They are not in this public repo:
-- ~/.hammerspoon/local_hammerspoon.lua is a symlink to wherever this machine
-- keeps them, created by scripts/setup_user_symlinks.sh and git-ignored --
-- the same trick as ~/.ssh/local_config. Hammerspoon already searches
-- ~/.hammerspoon/?.lua, so no package.path setup is needed here. Modules
-- read it through local_config.lua: a machine without the link still loads,
-- a broken link or file alerts and stops the reload.

-- Process-wide, and prompts on first run: hs.window/menu manipulation in
-- several modules below depends on it, so ask once here rather than from
-- whichever module happens to load first.
hs.accessibilityState(true)

require("force_us_layout")
require("url_dispatcher")
require("app_hotkeys")
require("clear_notifications")
require("ghostty_rshot")
require("dock_cycle")
require("appearance")
require("eye_breaks")
require("mpv_night_shift")
require("mic_mute")
require("chrome_tabs").start()
require("hud")
require("cmd_switcher")

-- hs CLI (`hs -c "..."`) for scripting and debugging from the shell. Where
-- stdin is not a terminal (a script, an agent's shell) give it `</dev/null`:
-- hs reads such a stdin for more code until it ends, and on one that never
-- does (an agent harness's socket) it hangs once the command has run, with
-- the result still in its buffer (2026-12-01).
-- cliInstall puts the man page in <prefix>/share/man/man1 but does not create
-- that directory; without it only `hs` installs and every later config load
-- logs "incomplete installation of 'hs' and 'hs.1'".
local cliPrefix = os.getenv("HOME") .. "/.local"
require("hs.ipc")
-- hs.ipc echoes print() to each connected `hs`, and one that was killed made
-- print() raise in every module for up to a minute.
require("print_guard")
if not hs.ipc.cliStatus(cliPrefix) then
  for _, dir in ipairs({ "/share", "/share/man", "/share/man/man1" }) do
    hs.fs.mkdir(cliPrefix .. dir)
  end
  hs.ipc.cliUninstall(cliPrefix)
  hs.ipc.cliInstall(cliPrefix)
end
