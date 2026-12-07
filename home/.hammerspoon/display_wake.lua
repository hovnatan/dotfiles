-- Which apps are asking macOS to keep the display awake. A video player
-- does for as long as its video plays, and a call or a slide show likewise,
-- so a holder means eyes are on the screen even with no input for minutes.
-- eye_breaks.lua asks before it takes idle time as time away.
--
-- Chrome's "Video Wake Lock" was seen on 2026-11-17 while its video played;
-- its "Playing audio" is a NoIdleSleepAssertion, about system sleep, and
-- is not counted: listening is not looking.
--
-- M.holder makes no Hammerspoon calls, so scripts/tests/display_wake_test.lua
-- runs it on saved answers.
local M = {}

-- The assertion types that keep the display on for a user-facing reason.
-- Not InternalPreventDisplaySleep: powerd holds that one for its own
-- display-off delay.
local DISPLAY_KINDS = { PreventUserIdleDisplaySleep = true, NoDisplaySleepAssertion = true }

-- Apps whose hold says nothing about anyone watching, each with why. A
-- holder not listed here stops idle time from counting as rest, so an app
-- that holds for no reason shows as never resting while idle: the menu
-- names it, and it belongs in this table.
local IGNORED = {
  WhatsApp = 'holds "net.whatsapp.idletimer" for as long as it runs, video or not (18 h on 2026-11-17)',
  caffeinate = "keeps the display on for an unattended job, not for a viewer",
}

-- The display holder in `assertions`, hs.caffeinate.currentAssertions()'s
-- answer ({ [pid] = { assertion, ... } }), that is not ignored, as
-- { app, kind, name }; or nil. Of several, the least by app and then name:
-- pids come in no order, and the same holders should give the same answer.
function M.holder(assertions)
  local best = nil
  for _, list in pairs(assertions) do
    for _, a in ipairs(list) do
      local app, name = a["Process Name"], a.AssertName
      if DISPLAY_KINDS[a.AssertType] and not IGNORED[app] then
        if type(app) ~= "string" or type(name) ~= "string" then
          error(
            string.format(
              "display_wake: a %s assertion with no process name or name (%s, %s)",
              a.AssertType,
              tostring(app),
              tostring(name)
            )
          )
        end
        if not best or app < best.app or (app == best.app and name < best.name) then
          best = { app = app, kind = a.AssertType, name = name }
        end
      end
    end
  end
  return best
end

-- The app (and its reason) keeping the display awake now, or nil. A call to
-- powerd of about 1 ms, so the eventtap thread can make it.
function M.watching()
  local assertions = hs.caffeinate.currentAssertions()
  if type(assertions) ~= "table" then
    error("display_wake: hs.caffeinate.currentAssertions() returned " .. tostring(assertions))
  end
  return M.holder(assertions)
end

return M
