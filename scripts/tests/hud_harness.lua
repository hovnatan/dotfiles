-- What the HUD tests share: the event log, eq and test, the sizes, loadMod,
-- which loads hud.lua and cmd_switcher.lua afresh on the doubles
-- (hud_doubles.lua), and the steps of a held switch. Each test file requires
-- this, with the repo path and the event log's as its arguments (hud_test.sh).
local repo = assert(arg[1], "pass the repo path")
package.path = repo .. "/home/.hammerspoon/?.lua;" .. repo .. "/scripts/tests/?.lua;" .. package.path
local file = assert(io.open(assert(arg[2], "pass the event log path"), "a"))
file:setvbuf("line")
local scenario = "setup"
local function note(fmt, ...)
  local line = os.date("!%Y-%m-%dT%H:%M:%SZ") .. " [" .. scenario .. "] " .. string.format(fmt, ...)
  file:write(line, "\n")
  io.stdout:write(line, "\n")
  io.stdout:flush()
end

local function eq(got, want, what)
  assert(got == want, string.format("%s: got %s, want %s", what, tostring(got), tostring(want)))
end

-- The HUD's sizes are ui_theme.lua's: what follows from them is worked out
-- here, the fixed parts written out.
local uiTheme = require("ui_theme")
local SIZES = uiTheme.hud.sizes
local SHELL_INSET = SIZES["shell-border"] + SIZES["shell-pad"]
local PANEL_W = 2 * SHELL_INSET + SIZES["rail-w"] + SIZES.gap + uiTheme.hud.paneW
local PANEL_H = SIZES["pane-h"] + 2 * SHELL_INSET
local ICON_DIMS = string.format("%dx%d", SIZES.icon, SIZES.icon)

local d = require("hud_doubles")
d.note = note
local cmdDown, cmdUp, press, stubHs, REX_APP, CHROME_APP, SLACK_APP, DEFAULT_WINDOWS =
  d.cmdDown, d.cmdUp, d.press, d.stubHs, d.REX_APP, d.CHROME_APP, d.SLACK_APP, d.DEFAULT_WINDOWS

local function loadMod(opts)
  opts = opts or {}
  d.world = {
    now = 1000.0,
    calls = {},
    scripts = {},
    alerts = {},
    activated = {},
    posted = {},
    execs = {},
    asked = {},
    actions = {},
    iconLookups = {},
    tasks = {},
    appPaths = { ["com.superlogical.rex"] = "/Applications/Rex.app" },
    missingIcons = opts.missingIcons,
    interfaceStyle = opts.interfaceStyle == nil and "Dark" or opts.interfaceStyle,
    windows = opts.windows or DEFAULT_WINDOWS,
    appsByPid = { [10] = REX_APP, [20] = CHROME_APP, [30] = SLACK_APP },
    frontApp = opts.frontApp or REX_APP,
    underPid = opts.underPid == nil and 10 or opts.underPid,
    axError = opts.axError,
    focusFail = opts.focusFail or false,
    listFail = opts.listFail or false,
    noCurrent = opts.noCurrent or false,
    searching = opts.searching or false,
    micMuted = opts.micMuted or false,
    eyeStatus = opts.eyeStatus or {
      title = "12m",
      due = false,
      snoozed = nil,
      shortWhen = "due in 12m",
      longWhen = "due in 50m",
      shortLength = "30s",
      longLength = "10m",
      lastIdleLine = "Last idle: 7m (12:05-12:12)",
      stopped = false,
    },
    banners = opts.banners or { { desc = "a" }, { desc = "b" } },
    chromeLocalState = opts.chromeLocalState,
    settings = {},
    deferRender = opts.deferRender or false,
  }

  for _, name in ipairs({
    "hud",
    "hud_rail",
    "hud_rows",
    "hud_symbols",
    "hud_icons",
    "rex_sessions",
    "cmd_switcher",
    "panel",
    "windowd",
    "chrome",
    "chrome_tabs",
    "chrome_names",
    "local_config",
    "shortcuts_registry",
    "event_log",
    "failure",
    "mic_mute",
    "eye_breaks",
    "clear_notifications",
  }) do
    package.loaded[name] = nil
  end
  package.loaded.local_config = opts.localConfig or {}
  package.loaded.task_runner = require("task_runner_double").new(d.world)
  package.loaded.panel_glass = require("panel_glass_double").new(d.world)
  package.loaded.sf_symbols = {
    mask = function(name, pt, box)
      return string.format("data:image/png;base64,symbol:%s:%s:%s", name, pt, box)
    end,
  }

  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          note("module: %s", string.format(fmt, ...))
        end, "/logs/hud"
      end,
    }
  end
  package.loaded.mic_mute = {
    status = function()
      return { muted = d.world.micMuted, talking = false, device = "MacBook Mic" }
    end,
    toggle = function()
      table.insert(d.world.actions, "mic_toggle")
    end,
  }
  package.loaded.eye_breaks = {
    status = function()
      local eb = package.loaded.eye_breaks
      d.world.eyeStatus.actions = {
        { id = "short", title = "Take a 30s Break Now", fn = eb.breakNow },
        { id = "long", title = "Take a 10m Break Now", fn = eb.longBreakNow },
        { id = "snooze", title = "Snooze This Break for 10m", fn = eb.snooze, disabled = not d.world.eyeStatus.due },
        {
          id = "long_snooze",
          title = "Snooze This Break for 30m",
          fn = eb.longSnooze,
          disabled = not d.world.eyeStatus.due,
        },
        { id = "cancel", title = "Cancel This Break", fn = eb.cancel, disabled = not d.world.eyeStatus.due },
      }
      return d.world.eyeStatus
    end,
    dueBreakNow = function()
      table.insert(d.world.actions, "eye_due")
    end,
    breakNow = function()
      table.insert(d.world.actions, "eye_short")
    end,
    longBreakNow = function()
      table.insert(d.world.actions, "eye_long")
    end,
    snooze = function()
      table.insert(d.world.actions, "eye_snooze")
    end,
    longSnooze = function()
      table.insert(d.world.actions, "eye_long_snooze")
    end,
    cancel = function()
      table.insert(d.world.actions, "eye_cancel")
    end,
  }
  package.loaded.clear_notifications = {
    bannersIfRunning = function()
      return #d.world.banners > 0 and d.world.banners or nil
    end,
    clearAll = function()
      table.insert(d.world.actions, "clear_notif")
    end,
  }

  _G.hs = stubHs()
  if opts.configdir then
    _G.hs.configdir = opts.configdir
  end
  if opts.prevShutdown then
    _G.hs.shutdownCallback = opts.prevShutdown
  end
  -- The badge the HUD looks up, registered by eye_breaks.lua.
  local registry = require("shortcuts_registry")
  registry.register({ id = "eye_break_due", group = "Global", keys = "⌥9", desc = "Start due eye break" })
  local mod = require("hud")
  require("cmd_switcher")
  d.world.navigate("didFinishNavigation")
  return mod
end

local function tile(id)
  for _, t in ipairs(d.world.lastPayload.rail) do
    if t.id == id then
      return t
    end
  end
  error("missing Rail tile: " .. id)
end

-- The last thing windowd was asked for.
local function lastAsked()
  return d.world.asked[#d.world.asked]
end

local function say(body)
  d.world.onMessage({ body = body })
end

-- Cmd+Tab (or `key`) held until the HUD shows: the list comes, then SHOW_DELAY
-- passes.
local function holdSwitch(key)
  cmdDown()
  eq(press(key or "tab"), true, "the switch key is swallowed")
  d.world.listTimer.fire()
  d.world.showTimer.fire()
end

-- Cmd+Tab (or `key`) let go of before the list has come, which then comes.
local function flick(key, flags)
  cmdDown()
  eq(press(key or "tab", flags), true, "the switch key is swallowed")
  eq(cmdUp(), false, "cmd up passes")
  d.world.listTimer.fire()
end

-- Cmd let go with the HUD up: the page is asked what is selected, and answers
-- `pane` and `id`.
local function releaseOn(pane, id)
  eq(cmdUp(), false, "cmd up passes")
  d.world.listTimer.fire()
  eq(d.world.scripts[#d.world.scripts], "commit()", "the page is asked to commit")
  say({ action = "commit", pane = pane, id = id })
end

local failures = 0
local function test(name, fn)
  scenario = name
  local ok, err = pcall(fn)
  if ok then
    note("PASS")
  else
    failures = failures + 1
    note("FAIL: %s", tostring(err))
  end
end

-- The last lines of a test file: how many failed, and the exit status.
local function finish()
  scenario = "summary"
  if failures > 0 then
    note("FAILED: %d scenario(s)", failures)
    os.exit(1)
  end
  note("ALL PASSED")
end

return {
  scenario = scenario,
  note = note,
  eq = eq,
  uiTheme = uiTheme,
  SIZES = SIZES,
  SHELL_INSET = SHELL_INSET,
  PANEL_W = PANEL_W,
  PANEL_H = PANEL_H,
  ICON_DIMS = ICON_DIMS,
  loadMod = loadMod,
  tile = tile,
  lastAsked = lastAsked,
  say = say,
  flick = flick,
  holdSwitch = holdSwitch,
  releaseOn = releaseOn,
  test = test,
  finish = finish,
}
