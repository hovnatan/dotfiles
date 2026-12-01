-- Which apps are asking macOS to keep the display awake. A video player
-- does for as long as its video plays, and a call or a slide show likewise,
-- so a holder means eyes are on the screen even with no input for minutes.
-- eye_breaks.lua asks before it takes idle time as time away.
--
--   pmset -g assertions            M.parse                   M.first
--   "... pid 70176(Google    -->   { app = "Google     -->   that holder, or
--    Chrome): [0x..] 00:00:05        Chrome", kind =         nil when every
--    NoDisplaySleepAssertion         "NoDisplaySleep-        holder is in
--    named: "Video Wake Lock""       Assertion", name =      IGNORED
--                                    "Video Wake Lock" }
--
-- Chrome's "Video Wake Lock" was seen on 2026-11-17 while its video played;
-- its "Playing audio" is a NoIdleSleepAssertion, about system sleep, and
-- is not counted: listening is not looking.
--
-- M.parse and M.first make no Hammerspoon calls, so
-- scripts/tests/display_wake_test.lua runs them on saved pmset output.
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

-- Every display holder in `text`, the output of `pmset -g assertions`, in
-- its order. Raises on text that is not that output, or a display line it
-- cannot read: an empty list there would say "nobody is watching".
function M.parse(text)
  local listing = text:match("\nListed by owning process:\n(.*)")
  if not listing then
    -- With nothing held at all pmset prints no listing (2026-11-18, away
    -- under a locked screen with no job running: this raised, and the
    -- break timer stopped on it). That output was not kept; what follows
    -- is from pmset's disassembly (otool -tV /usr/bin/pmset). Either of
    -- its two forms is "no holders":
    --   "   PreventUserIdleDisplaySleep    0"   the counts table, printed as
    --                                           ever, with the listing left
    --                                           out: no process holds any
    --   "No assertions."                        in place of the table: the
    --                                           status call failed
    -- Any other text is not one this parser knows, and the error shows it.
    if text:find("No assertions.", 1, true) or text:match("%s+PreventUserIdleDisplaySleep%s+0%s") then
      return {}
    end
    error(
      'display_wake: no "Listed by owning process:" section in the pmset output; its format changed. It starts: '
        .. text:sub(1, 400)
    )
  end
  -- The kernel's own assertions follow, in another format.
  listing = listing:match("^(.-)\nKernel Assertions:") or listing

  local holders = {}
  for line in listing:gmatch("[^\n]+") do
    -- "   pid 70176(Google Chrome): [0x000a11c000058b0a] 00:00:05 NoDisplaySleepAssertion named: "Video Wake Lock"  "
    -- The app name may hold parentheses ("Google Chrome Helper (Renderer)").
    local app, kind, name = line:match('^%s+pid %d+%((.-)%): %[0x%x+%] [%d:]+ (%S+) named: "(.*)"')
    if app and DISPLAY_KINDS[kind] then
      table.insert(holders, { app = app, kind = kind, name = name })
    elseif not app and line:match("^%s+pid %d") then
      for display in pairs(DISPLAY_KINDS) do
        if line:find(display, 1, true) then
          error("display_wake: cannot read this pmset line; its format changed: " .. line)
        end
      end
    end
  end
  return holders
end

-- The first holder that is not ignored, or nil.
function M.first(holders)
  for _, holder in ipairs(holders) do
    if not IGNORED[holder.app] then
      return holder
    end
  end
  return nil
end

-- The app (and its reason) keeping the display awake now, or nil.
function M.watching()
  local out, ok, _, code = hs.execute("/usr/bin/pmset -g assertions")
  if not ok then
    error(string.format("display_wake: pmset -g assertions failed (exit %s): %s", tostring(code), tostring(out)))
  end
  return M.first(M.parse(out))
end

-- hs.task decodes stdout strictly as UTF-8 and hands Lua nil if any single
-- byte is invalid; pmset can emit non-UTF-8 USB device names (e.g. MacRoman
-- 0xa8 in a mouse product string, seen 2026-11-30). Drop invalid bytes with
-- iconv while keeping pmset's exit status.
local ASYNC_CMD = "out=$(/usr/bin/pmset -g assertions) || exit $?; "
  .. 'printf "%s\\n" "$out" | /usr/bin/iconv -c -f UTF-8 -t UTF-8'

-- Asynchronous version for Hammerspoon timers: runs pmset via hs.task
-- without blocking the UI/eventtap thread, calling done(true, holder) or
-- done(false, errMsg). Returns the started task so callers can retain it.
function M.watchingAsync(done)
  local task = hs.task.new("/bin/sh", function(code, out, err)
    if code ~= 0 then
      done(
        false,
        string.format(
          "display_wake: pmset -g assertions failed (exit %s): %s%s",
          tostring(code),
          tostring(out),
          tostring(err)
        )
      )
      return
    end
    if type(out) ~= "string" then
      done(false, "display_wake: pmset -g assertions returned non-UTF-8 or nil output")
      return
    end
    local ok, result = pcall(function()
      return M.first(M.parse(out))
    end)
    if not ok then
      done(false, tostring(result))
      return
    end
    done(true, result)
  end, { "-c", ASYNC_CMD })
  if not task or not task:start() then
    done(false, "display_wake: could not start /usr/bin/pmset -g assertions")
    return nil
  end
  return task
end

return M
