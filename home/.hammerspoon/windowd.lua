-- windowd's client, for the modules that list windows and bring one forward.
-- The daemon (https://github.com/hovnatan/windowd) is asked because
-- Hammerspoon's own hs.window sees the current Space's windows only.
--
--   windowd.lua --"list"--> windowd --> every app's windows, on every Space,
--                                       the most recently used first
--   windowd.lua --"focus <id>"--> windowd --> that window to front,
--                                             switching to its Space
--
-- The order is the daemon's. Started with `--dwell <seconds>`, it counts a
-- window as used only once it has kept the focus that long, so a glance at
-- one on the way to another does not displace the window before it; without,
-- every focus counts. Nothing of it is kept here.
--
-- A request is a message on the daemon's Mach port (hs.ipc), answered within
-- the call (0.16 ms for the round trip, 2026-12-02), so a failure raises
-- where the caller can still act on it (the picker gives the keyboard back, a
-- click is handed to the Dock). Within the call is not alone, though: hs.ipc
-- runs Hammerspoon's run loop while it waits, so taps and timers fire inside
-- a call, and a caller looks at its own state again once it is back.
local M = {}

local PORT = "com.hovnatan.windowd"
-- The message ids, as the daemon's Sources/WindowdCore/Wire.swift has them.
local LIST, FOCUS = 1, 2
-- Seconds the daemon gets to answer; hs.ipc allows as many again to send,
-- which only a daemon that reads nothing uses up. A list waits 0.15 s on the
-- apps at most. A focus waits up to 1 s on a hung app three times over (its
-- state, out of the Dock, to the front), and is not given up on before the
-- daemon has: the window would come forward after the alert.
local LIST_WAIT, FOCUS_WAIT = 2, 4
local RESTART = "launchctl kickstart -k gui/$(id -u)/" .. PORT
local INSTALL = "~/.dotfiles/scripts/setup_user_symlinks.sh"

-- Whether `windows` (allWindows', or an app's of them) begins with the
-- current window: the one with the focus, or the one the HUD is up over. Not
-- so when no window has the focus, and a step from "the current one" then
-- starts before the first.
function M.leadsWithCurrent(windows)
  return windows[1] ~= nil and windows[1].isCurrent == true
end

-- Those of `windows` (allWindows') that belong to the app `bundle`.
function M.ofApp(windows, bundle)
  local out = {}
  for _, window in ipairs(windows) do
    if window.appBundleId == bundle then
      table.insert(out, window)
    end
  end
  return out
end

-- fail, log: the calling module's own (failure.lua, event_log.lua), so what
-- goes wrong here is alerted and raised under that module's name, and each
-- request is a line of its log.
function M.new(fail, log)
  local A = {}

  -- The port is the daemon's as it ran when first asked: one restarted since
  -- has another, which isValid() tells.
  local port

  -- Send the message `id` with `body`, waiting `wait` seconds: the daemon's
  -- reply decoded and the milliseconds it took, else alerted and raised,
  -- naming `what`. The daemon says why it could not, e.g. that a window
  -- closed since the list, or that it lacks the Accessibility permission.
  local function ask(id, body, what, wait)
    if not (port and port:isValid()) then
      local ok, made = pcall(hs.ipc.remotePort, PORT)
      if not ok then
        fail(
          string.format(
            "%s failed: windowd is not running (%s). Start it: %s. Never installed on this Mac: %s",
            what,
            tostring(made),
            RESTART,
            INSTALL
          )
        )
      end
      port = made
    end
    local started = hs.timer.secondsSinceEpoch()
    -- A daemon gone since isValid() makes the send raise, not return false.
    local called, sent, reply = pcall(port.sendMessage, port, body, id, wait)
    if not called then
      port = nil
      fail(string.format("%s failed: windowd went away (%s). Start it: %s", what, tostring(sent), RESTART))
    end
    if not sent then
      fail(
        string.format(
          "%s failed: windowd did not answer within %d s (%s) and may still be at it. If it stays so, restart it: %s",
          what,
          wait,
          tostring(reply),
          RESTART
        )
      )
    end
    local ok, decoded = pcall(hs.json.decode, reply)
    if not ok or type(decoded) ~= "table" or type(decoded.ok) ~= "boolean" then
      fail(string.format("%s failed: windowd's reply is not as expected: %q", what, tostring(reply):sub(1, 80)))
    end
    if not decoded.ok then
      fail(string.format("%s failed: %s", what, tostring(decoded.error)))
    end
    return decoded, (hs.timer.secondsSinceEpoch() - started) * 1000
  end

  -- Every window the daemon knows about, the most recently used first, e.g.
  -- { { id = 19321, title = "[vm/api]", appBundleId = "com.mitchellh.ghostty",
  -- appName = "Ghostty", isMinimized = false, isFullscreen = true,
  -- isCurrent = true }, ..., searching = 0 }. `searching` is how many apps
  -- the daemon is still searching for windows: above 0, the list may yet
  -- grow (the seconds after the daemon starts).
  function A.allWindows()
    local reply, ms = ask(LIST, "", "listing windows", LIST_WAIT)
    if type(reply.windows) ~= "table" or type(reply.searching) ~= "number" then
      fail(
        "listing windows failed: windowd's reply lacks its windows or its searching count. "
          .. "An older windowd runs: update its clone and run its install.sh"
      )
    end
    local windows = reply.windows
    windows.searching = reply.searching
    log(
      "windowd: %d windows in %.1f ms%s",
      #windows,
      ms,
      windows.searching > 0 and string.format(", %d apps still searched", windows.searching) or ""
    )
    return windows
  end

  -- The windows of the app `bundle`, the most recently used first.
  function A.windows(bundle)
    return M.ofApp(A.allWindows(), bundle)
  end

  -- Bring the window `id` (a number, or a string of one: 19321 or "19321")
  -- to front, switching to its Space. %d: the JSON's ids can come as floats,
  -- which `..` would write as "19321.0".
  function A.focus(id)
    local n = string.format("%d", id)
    local _, ms = ask(FOCUS, n, "bringing window " .. n .. " forward", FOCUS_WAIT)
    log("windowd: window %s forward in %.0f ms", n, ms)
  end

  return A
end

return M
