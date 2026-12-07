-- display_wake.lua's holder on saved hs.caffeinate.currentAssertions() answers,
-- and its watching on a stand-in hs.caffeinate.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("eye_breaks_harness")
local eq, raises, begin = h.eq, h.raises, h.begin

local function assertion(app, kind, name)
  return { ["Process Name"] = app, AssertType = kind, AssertName = name }
end

local function described(holder)
  return holder and (holder.app .. "/" .. holder.kind .. "/" .. holder.name) or "nobody"
end

-- --- display_wake: who keeps the display awake --------------------------------
begin("display_wake")
local wake = require("display_wake")
local WHATSAPP = assertion("WhatsApp", "PreventUserIdleDisplaySleep", "net.whatsapp.idletimer")
local CAFFEINATE_D = assertion("caffeinate", "PreventUserIdleDisplaySleep", "caffeinate command-line tool")
local VIDEO = assertion("Google Chrome", "NoDisplaySleepAssertion", "Video Wake Lock")
-- The holders of 2026-11-17, cut down: a video in Chrome, WhatsApp open, a
-- caffeinate that only holds the system awake, and powerd's own display hold.
local ASSERTIONS = {
  [566] = { assertion("powerd", "InternalPreventDisplaySleep", "com.apple.powermanagement.delayDisplayOff") },
  [18939] = { assertion("caffeinate", "PreventUserIdleSystemSleep", "caffeinate command-line tool") },
  [14655] = { WHATSAPP },
  [70176] = { assertion("Google Chrome", "NoIdleSleepAssertion", "Playing audio"), VIDEO },
}
local CHROME_VIDEO = "Google Chrome/NoDisplaySleepAssertion/Video Wake Lock"
eq(described(wake.holder(ASSERTIONS)), CHROME_VIDEO, "Chrome's video")
eq(wake.holder({ [1] = { WHATSAPP } }), nil, "WhatsApp alone is nobody watching")
eq(wake.holder({ [1] = { CAFFEINATE_D } }), nil, "caffeinate -d is nobody watching")

-- Of two holders, the same one whatever order the pids come in.
local ZOOM = assertion("zoom.us", "PreventUserIdleDisplaySleep", "Zoom meeting")
eq(described(wake.holder({ [1] = { ZOOM }, [2] = { VIDEO } })), CHROME_VIDEO, "the least by app")
eq(described(wake.holder({ [2] = { ZOOM }, [1] = { VIDEO } })), CHROME_VIDEO, "in either order")

-- The answer of 2026-12-07: the mouse's product name carries the ® that pmset
-- printed as a byte that is not UTF-8. No display holder.
local MOUSE = "com.apple.iohideventsystem.queue.tickle service:AppleUserHIDEventService"
  .. " product:Microsoft Wireless Optical Mouse® 1.00 eventType:17"
eq(wake.holder({ [430] = { assertion("WindowServer", "UserIsActive", MOUSE) } }), nil, "no display holder")
eq(wake.holder({}), nil, "nothing held is no holder")

-- A display holder with no name to give it is not readable.
raises(
  "no process name or name",
  "a display holder with no name",
  wake.holder,
  { [9] = { { ["Process Name"] = "Zoom", AssertType = "PreventUserIdleDisplaySleep" } } }
)

begin("display_wake: watching")
local answer
_G.hs = {
  caffeinate = {
    currentAssertions = function()
      return answer
    end,
  },
}
answer = ASSERTIONS
eq(wake.watching().app, "Google Chrome", "the holder")
answer = {}
eq(wake.watching(), nil, "nobody")
answer = nil
raises("currentAssertions() returned nil", "no answer from macOS", wake.watching)
_G.hs = nil

h.finish()
