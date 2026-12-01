-- AltTab's command line, for the modules that list windows and bring one
-- forward (middle_menu.lua, cmd_switcher.lua, dock_cycle.lua). It asks the
-- AltTab running:
--
--   AltTab --detailed-list --> every app's windows, as JSON
--   AltTab --focus=<id>    --> that window to front, switching to its Space
--
-- Why AltTab: it keeps the order windows were last focused in, across
-- fullscreen Spaces and across Hammerspoon reloads, and it sees every
-- instance of an app. hs.window sees only the current Space's windows, and a
-- history kept here lasts only as long as Hammerspoon does.
--
-- Both calls run in Hammerspoon's process and hold its one thread: the list
-- 14 to 33 ms over five runs (2026-12-01), the focus 12 ms (2026-11-06), the
-- CLI's own 2 s each way bounding a hung AltTab.
-- In-process, a failure raises where the caller can still act on it (the
-- picker gives the keyboard back, a click is handed to the Dock); an
-- hs.task's would come too late.
local M = {}

local ALTTAB = "/Applications/AltTab.app/Contents/MacOS/AltTab"

-- fail: the calling module's own (failure.lua), so what goes wrong here is
-- alerted and raised under that module's name.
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

function M.new(fail)
  local A = {}

  -- Run AltTab with `args`: what it printed, else alerted and raised, naming
  -- `what`. AltTab says why on stderr, e.g. that it is not running, or that a
  -- window closed since the list; the shell, if AltTab is not installed.
  local function run(args, what)
    local out, _, _, rc = hs.execute(ALTTAB .. " " .. args .. " 2>&1")
    if rc ~= 0 then
      fail(string.format("%s failed (exit %s): %s", what, tostring(rc), out:match("^(.-)%s*$")))
    end
    return out
  end

  -- Every window AltTab knows about, the most recently focused first, e.g.
  -- { { id = 19321, title = "[vm/api]", appBundleId = "com.mitchellh.ghostty",
  -- appName = "Ghostty", lastFocusOrder = 0, isMinimized = false, ... }, ... }.
  function A.allWindows()
    local out = run("--detailed-list", "listing windows")
    local ok, reply = pcall(hs.json.decode, out)
    if not ok or type(reply) ~= "table" or type(reply.windows) ~= "table" then
      fail(string.format("AltTab's window list is not as expected: %q", out:match("^(.-)%s*$"):sub(1, 80)))
    end

    table.sort(reply.windows, function(a, b)
      return a.lastFocusOrder < b.lastFocusOrder
    end)
    return reply.windows
  end

  -- The windows of the app `bundle`, the most recently focused first.
  function A.windows(bundle)
    return M.ofApp(A.allWindows(), bundle)
  end

  -- Bring the window `id` (a number, or a string of one: 19321 or "19321")
  -- to front, switching to its Space. %d: the JSON's ids can come as floats,
  -- which `..` would write as "19321.0".
  function A.focus(id)
    local n = string.format("%d", id)
    run("--focus=" .. n, "bringing window " .. n .. " forward")
  end

  return A
end

return M
