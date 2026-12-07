-- display_wake.lua's parse and first on saved `pmset -g assertions` output,
-- and its watchingAsync on a stand-in hs.task.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("eye_breaks_harness")
local at, check, eq, raises, begin, start = h.at, h.check, h.eq, h.raises, h.begin, h.start

-- --- display_wake: who keeps the display awake, from pmset's output -----------
begin("display_wake")
local wake = require("display_wake")
-- `pmset -g assertions` of 2026-11-17, cut down: a video in Chrome, WhatsApp
-- open, a caffeinate that only holds the system awake.
local PMSET = [[
2026-11-17 13:40:40 -0500
Assertion status system-wide:
   PreventUserIdleDisplaySleep    1
   InternalPreventDisplaySleep    1
   PreventUserIdleSystemSleep     1
Listed by owning process:
   pid 566(powerd): [0x000a10de00108d5c] 00:01:39 InternalPreventDisplaySleep named: "com.apple.powermanagement.delayDisplayOff"
	Timeout will fire in 80 secs Action=TimeoutActionTurnOff
   pid 18939(caffeinate): [0x000a119100018b02] 00:00:51 PreventUserIdleSystemSleep named: "caffeinate command-line tool"
	Details: caffeinate asserting for 300 secs
	Localized=THE CAFFEINATE TOOL IS PREVENTING SLEEP.
   pid 14655(WhatsApp): [0x0009102700058c64] 18:13:22 PreventUserIdleDisplaySleep named: "net.whatsapp.idletimer"
   pid 70176(Google Chrome): [0x000a11c000018b0b] 00:00:04 NoIdleSleepAssertion named: "Playing audio"
   pid 70176(Google Chrome): [0x000a11c000058b0a] 00:00:05 NoDisplaySleepAssertion named: "Video Wake Lock"
Kernel Assertions: 0x104=USB,MAGICWAKE
   id=553  level=255 0x4=USB creat= description=com.apple.usb.externaldevice.00200000 owner=USB3.2 Hub
]]
local holders = wake.parse(PMSET)
local seen = {}
for _, holder in ipairs(holders) do
  table.insert(seen, holder.app .. "/" .. holder.kind .. "/" .. holder.name)
end
eq(
  table.concat(seen, " "),
  "WhatsApp/PreventUserIdleDisplaySleep/net.whatsapp.idletimer Google Chrome/NoDisplaySleepAssertion/Video Wake Lock",
  "the display holders, and not powerd's own, the audio or the system-sleep ones"
)
check(wake.first(holders).app == "Google Chrome", "WhatsApp is ignored, Chrome's video is the holder")
check(wake.first({ holders[1] }) == nil, "WhatsApp alone is nobody watching")
check(wake.first({ { app = "caffeinate" } }) == nil, "caffeinate -d is nobody watching")

-- An app name with parentheses of its own, and a listing with no holder.
local helper = wake.parse(
  "x\nListed by owning process:\n"
    .. '   pid 9(Google Chrome Helper (Renderer)): [0x00ab] 00:10:00 NoDisplaySleepAssertion named: "Video Wake Lock"  \n'
)
check(#helper == 1 and helper[1].app == "Google Chrome Helper (Renderer)", "an app name with parentheses")
check(#wake.parse("x\nListed by owning process:\nKernel Assertions: 0x4=USB\n") == 0, "an empty listing is no holders")

-- Nothing held at all: pmset leaves the listing out. Its counts then say
-- so (the output of 2026-11-18, cut down, less its listing), or it prints
-- "No assertions." alone; both are no holders.
local NOTHING_HELD = [[
2026-11-18 14:52:22 -0500
Assertion status system-wide:
   UserIsActive                   0
   PreventUserIdleDisplaySleep    0
   PreventUserIdleSystemSleep     0
Kernel Assertions: 0x104=USB,MAGICWAKE
   id=553  level=255 0x4=USB creat= description=com.apple.usb.externaldevice.00200000 owner=USB3.2 Hub
]]
check(#wake.parse(NOTHING_HELD) == 0, "no listing and a count of 0 is no holders")
check(#wake.parse("2026-11-18 14:52:22 -0500\nNo assertions.\n") == 0, '"No assertions." is no holders')
-- But a display holder counted and no listing to name it is not readable.
raises(
  'no "Listed by owning process:" section',
  "a count of 1 with no listing",
  wake.parse,
  (NOTHING_HELD:gsub("PreventUserIdleDisplaySleep    0", "PreventUserIdleDisplaySleep    1"))
)

-- Output it cannot read raises: an empty answer would say "nobody watching".
raises('no "Listed by owning process:" section', "text that is not pmset output", wake.parse, "pmset: unknown option\n")
raises(
  "cannot read this pmset line",
  "an unreadable display line",
  wake.parse,
  "x\nListed by owning process:\n   pid 9 Chrome NoDisplaySleepAssertion Video Wake Lock\n"
)

-- watchingAsync, through the real task_runner: pmset's stdout through iconv,
-- the holder handed on, and a failed or undecodable answer failed.
begin("display_wake: watchingAsync")
local world = { tasks = {} }
_G.hs = {
  task = require("hs_task_double").new(world),
  timer = {
    doAfter = function(seconds)
      return { seconds = seconds, stop = function() end }
    end,
  },
}
local failed, holder
local function fail(msg)
  failed = msg
  error(msg, 0)
end
local runTask = require("task_runner").new(fail, function(fn, ...)
  return pcall(fn, ...)
end)
local function ask(code, out, err)
  failed, holder = nil, nil
  wake.watchingAsync(runTask, fail, function(result)
    holder = result
  end)
  world.tasks[#world.tasks].callback(code, out, err)
end
ask(0, PMSET, "")
local task = world.tasks[1]
check(task.path == "/bin/sh" and task.args[2]:find("iconv", 1, true) ~= nil, "sanitizes stdout via iconv")
check(holder and holder.app == "Google Chrome" and failed == nil, "the holder handed on")
ask(1, "", "permission denied")
check(holder == nil and failed and failed:find("exit 1", 1, true) ~= nil, "a non-zero exit failed")
ask(0, nil, "")
check(holder == nil and failed and failed:find("not UTF-8", 1, true) ~= nil, "undecodable stdout failed")
_G.hs = nil

h.finish()
