-- The HUD (hud.lua) by keyboard:
--
--   Left ⌘ tapped alone   opens it centered, or closes it. Not in a chord,
--                         not held past CMD_MAX_HOLD, and not Right ⌘, which
--                         is Superwhisper's
--   ⌘⇥ / ⇧⌘⇥              hold-to-switch over every window
--   ⌘` / ⇧⌘`              the same over the windows of the app in front.
--                         Zathura's viewers, each a process of its own, are
--                         one app here: windowd lists them by bundle id
--   ⌘1 … / ⇧⌘1 …          the same over the windows of one app, whatever is
--                         in front (NUMBERED_APPS)
--
-- A switch runs from its first key to ⌘ coming up:
--
--   ⌘⇥ --> windowd's list is asked for, off the tap; the row after the window
--          in front is stepped to (the 1st, of an app that is not in front)
--     ⌘ up within SHOW_DELAY --> that window comes forward, with no HUD
--     else, or at once if the HUD is up already --> the HUD, on that row. Its
--              page owns the selection from here: ⇥ ` ↓ step forward, ⇧ ↑ step
--              back, and ⌘ up commits it, all passed on to it
--   a digit --> a step forward when the switch is its own, else a new switch
--               over its app, in the HUD at once if the old one had it
--   s --> the switch ends and the HUD opens (or stays open) in Search so ⌘ can
--         be released to type
--   Esc, a pick by mouse, the HUD closed any other way --> the switch is over
--
-- The keys are swallowed in a tap, so macOS's own switcher stays closed. The
-- window order and the focus are windowd's (windowd.lua).
-- Not an hs.hotkey: ⌘ tapped alone and ⌘ coming up are seen by a tap only,
-- and the switch's keys are read in the same one.
local windowdMod = require("windowd")
local chrome = require("chrome")
local ghostty = require("ghostty")
local hud = require("hud")
local shortcuts = require("shortcuts_registry")
local slack = require("slack")

local M = {}

local log
log, M.logDir = require("event_log").new("cmd_switcher", { console = false })
local fail, guarded = require("failure").new("cmd_switcher", log)
local windowd = windowdMod.new(fail, log)

local TYPES = hs.eventtap.event.types
local function keycode(name)
  return assert(hs.keycodes.map[name], "cmd_switcher: hs.keycodes.map has no " .. name)
end
local LEFT_CMD = keycode("cmd")
local ESC_KEY = keycode("escape")
local SEARCH_KEY = keycode("s")
-- The apps with a switch key of their own: ⌘ and the digit of their place.
local NUMBERED_APPS = {
  { bundle = ghostty.BUNDLE_ID, name = "Ghostty" },
  { bundle = chrome.BUNDLE_ID, name = "Chrome" },
  { bundle = slack.BUNDLE_ID, name = "Slack" },
}

-- The windows each switch key steps through (all, or those of `app`, which
-- is the one in front where the key names none), and what the HUD shows as
-- held.
local SWITCH_KEYS = {
  [keycode("tab")] = { scope = "all", held = "⌘⇥" },
  [keycode("`")] = { scope = "app", held = "⌘`" },
}
for n, app in ipairs(NUMBERED_APPS) do
  SWITCH_KEYS[keycode(tostring(n))] = { scope = "app", app = app, held = "⌘" .. n }
end
local STEP_KEYS = { [keycode("down")] = 1, [keycode("up")] = -1 }
local CMD_MAX_HOLD = 0.30 -- seconds; longer holds do not count as a tap

-- How long ⌘ stays down, once the list has come, before the HUD shows. Most
-- switches are let go of sooner and need none: of 106 on 2026-12-01, with no
-- delay, 33 ended before the HUD had rendered and 40 within 100 ms of it
-- showing, 38 of those before it had painted.
local SHOW_DELAY = 0.1 -- seconds

-- When Left ⌘ went down with nothing else held; nil once a key, a click or
-- another modifier has made it a chord.
local cmdDownAt = nil

-- The switch under way, else nil:
--   key          SWITCH_KEYS' entry for the key that began it
--   steps        rows to step from the window in front, until the list comes
--   ending       commit or search, asked for before the list came
--   shiftDown    ⇧ is held, so only its next going down is a step back
--   immediate    it took over from a switch the HUD had, so the HUD turns to
--                it with no SHOW_DELAY, that one's render in flight or not
--   list, index  the pane's windows and the one stepped to, once listed
--   app          the key's app, else the one in front when list() ran
--   allWindows   windowd.allWindows() from list()
--   showTimer    shows the HUD after SHOW_DELAY
--   shown        the HUD has it, and its page the selection
local switch = nil

-- A timer that is collected never fires, so each is held until it has.
local deferred = {}

-- Runs fn(...) guarded once the tap's callback has returned, so that what it
-- does (windowd's call, the panel) does not hold the event up.
local function defer(fn, ...)
  local args = table.pack(...)
  local timer
  timer = hs.timer.doAfter(0, function()
    deferred[timer] = nil
    guarded(fn, table.unpack(args, 1, args.n))
  end)
  deferred[timer] = true
end

local function wrapIndex(index, delta, count)
  if count == 0 then
    return 0
  end
  return (index - 1 + delta) % count + 1
end

local function endSwitch()
  if switch and switch.showTimer then
    switch.showTimer:stop()
  end
  switch = nil
end

-- Runs a step of the switch, which a failure ends: left standing, it would go
-- on swallowing keys with nothing to show for them.
local function switchStep(fn, ...)
  if not guarded(fn, ...) then
    endSwitch()
  end
end

-- ⌘ is up: what the switch `sw` came to goes forward.
local function commit(sw)
  if sw.shown and hud.isOpen() then
    hud.commitSwitch()
    return
  end
  local target = sw.list[sw.index]
  -- Either render() is still in flight (closing cancels it, so it never
  -- flashes) or the HUD was already open before a flick.
  local hudUp = sw.shown or hud.isOpen()
  if not target then
    if hudUp then
      hud.close("cmd-switch")
    end
    return
  end
  if hudUp then
    if not hud.pickWindow(target.id) then
      return
    end
  else
    windowd.focus(target.id)
  end
  log("%s: window %d forward, no HUD", sw.key.held, target.id)
end

local function showHud(sw)
  sw.showTimer = nil
  sw.shown = true
  hud.openSwitch(sw.app, sw.allWindows, sw.key.scope, sw.index, sw.key.held)
end

-- s was pressed: the switch `sw`, over, leaves the HUD in Search, shown now
-- if it was not yet.
local function search(sw)
  log("%s: search", sw.key.held)
  if not sw.shown then
    showHud(sw)
  end
  hud.startSearch()
end

local function list(sw)
  if switch ~= sw then
    return
  end
  local app = sw.key.app or hud.appInFront()
  local allWindows = windowd.allWindows()
  -- Esc or another switch key may have come while the daemon was asked.
  if switch ~= sw then
    return
  end
  sw.app = app
  sw.allWindows = allWindows
  sw.list = allWindows
  if sw.key.scope == "app" then
    sw.list = app and windowdMod.ofApp(allWindows, app.bundle) or {}
  end
  -- A step back from before the first row is onto the last, as from the first.
  local from = (windowdMod.leadsWithCurrent(sw.list) or sw.steps < 0) and 1 or 0
  sw.index = wrapIndex(from, sw.steps, #sw.list)
  log("%s: over %s, %d windows", sw.key.held, app and tostring(app.bundle) or "no app", #sw.list)
  if sw.ending then
    endSwitch()
    sw.ending(sw)
    return
  end
  if hud.isOpen() or sw.immediate then
    showHud(sw)
    return
  end
  sw.showTimer = hs.timer.doAfter(SHOW_DELAY, function()
    switchStep(showHud, sw)
  end)
end

local function step(delta)
  local sw = switch
  if sw.list then
    sw.index = wrapIndex(sw.index, delta, #sw.list)
  else
    sw.steps = sw.steps + delta
  end
  if sw.shown then
    hud.stepSwitch(delta)
  end
end

local function cancel()
  local sw = switch
  endSwitch()
  log("%s: cancelled", sw.key.held)
  if sw.shown then
    hud.close("cmd-switch cancelled")
  end
end

-- The switch ends in `ending` (commit or search): now, or when the list
-- comes. The first one asked for is the one it gets.
local function finish(ending)
  local sw = switch
  if sw.list then
    endSwitch()
    defer(ending, sw)
  else
    sw.ending = sw.ending or ending
  end
end

local function startSwitch(switchKey, shiftDown)
  local immediate = switch and switch.shown
  endSwitch()
  switch = { key = switchKey, steps = shiftDown and -1 or 1, shiftDown = shiftDown, immediate = immediate }
  defer(switchStep, list, switch)
end

local function onKeyDown(event)
  cmdDownAt = nil
  local keyCode = event:getKeyCode()
  local switchKey = SWITCH_KEYS[keyCode]
  if switch then
    if keyCode == ESC_KEY then
      switchStep(cancel)
      return true
    end
    local flags = event:getFlags()
    local cmdOnly = flags.cmd and not flags.ctrl and not flags.alt
    if keyCode == SEARCH_KEY and cmdOnly then
      finish(search)
      return true
    end
    if switchKey and cmdOnly and switchKey.app and switchKey ~= switch.key then
      startSwitch(switchKey, flags.shift)
      return true
    end
    local delta = STEP_KEYS[keyCode]
    if switchKey and cmdOnly then
      delta = 1
    end
    if delta then
      switchStep(step, delta)
    end
    return delta ~= nil
  end

  if not switchKey then
    return false
  end
  local flags = event:getFlags()
  if not (flags:containExactly({ "cmd" }) or flags:containExactly({ "cmd", "shift" })) then
    return false
  end
  startSwitch(switchKey, flags.shift)
  return true
end

local function leftCmd(flags)
  if flags.cmd then
    cmdDownAt = flags:containExactly({ "cmd" }) and hs.timer.secondsSinceEpoch() or nil
    return
  end
  if not cmdDownAt then
    return
  end
  local held = hs.timer.secondsSinceEpoch() - cmdDownAt
  cmdDownAt = nil
  if held <= CMD_MAX_HOLD then
    log("left ⌘ tapped (%.0f ms): HUD toggled", held * 1000)
    defer(hud.toggle, "left-cmd toggle")
  end
end

local function onFlagsChanged(event)
  local flags = event:getFlags()
  if switch and not flags.cmd then
    cmdDownAt = nil
    finish(commit)
    return false
  end
  if switch then
    local pressed = flags.shift and not switch.shiftDown and not flags.ctrl and not flags.alt
    switch.shiftDown = flags.shift
    if pressed then
      switchStep(step, -1)
    end
    return false
  end

  if event:getKeyCode() ~= LEFT_CMD then
    cmdDownAt = nil
    return false
  end
  guarded(leftCmd, flags)
  return false
end

local function onEvent(event)
  local kind = event:getType()
  if kind == TYPES.keyDown then
    return onKeyDown(event)
  end
  if kind == TYPES.flagsChanged then
    return onFlagsChanged(event)
  end
  -- A click with ⌘ held makes it a chord, not a tap.
  cmdDownAt = nil
  return false
end

hud.onClose(function()
  if switch and switch.shown then
    endSwitch()
  end
end)

M.tap = hs.eventtap.new(
  { TYPES.flagsChanged, TYPES.keyDown, TYPES.leftMouseDown, TYPES.rightMouseDown, TYPES.otherMouseDown },
  onEvent
)
M.tap:start()

require("shutdown").add(function()
  endSwitch()
  M.tap:stop()
end)

shortcuts.register({
  group = "Global",
  keys = "Left ⌘",
  desc = "HUD, centered (tap)",
})
shortcuts.register({
  group = "Global",
  keys = "⌘⇥ / ⇧⌘⇥",
  desc = "Switch windows (HUD)",
})
shortcuts.register({
  group = "Global",
  keys = "⌘` / ⇧⌘`",
  desc = "Switch app windows (HUD)",
})
for n, app in ipairs(NUMBERED_APPS) do
  shortcuts.register({
    group = "Global",
    keys = string.format("⌘%d / ⇧⌘%d", n, n),
    desc = "Switch " .. app.name .. " windows (HUD)",
  })
end

return M
