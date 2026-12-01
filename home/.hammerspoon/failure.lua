-- Loud failures for the Hammerspoon modules: fail() alerts where a thing
-- went wrong and raises; guarded() runs code whose errors would otherwise
-- reach no one (a timer's, a callback's go to the Console only) and alerts
-- one that no fail() has alerted yet. So each error is alerted once:
--
--   local fail, guarded = require("failure").new("picker", log)
--
--   fail("no screen at (700, 500)")
--     -> log "ERROR no screen at (700, 500)", alert "picker: no screen ...",
--        raise "picker: no screen ..." (level 0: no position)
--   guarded(fn, ...)           runs fn(...); returns true and its result, or false
--     fn raised via any module's fail()  -> nothing more (alerted)
--     fn raised anything else            -> alerted as
--                                           "picker: unexpected error: ..."
--
-- One record of the last failure serves every module: an error propagates
-- at once, on Hammerspoon's one thread, so no other fail() can run between
-- one alerting and the guard catching it. Without it, a guard had to ask
-- each module it calls into for that module's last failure.
local toast = require("toast")

local M = {}

-- The message the last fail() raised, of whichever module.
M.last = nil

-- Whether `err` (a caught error) was raised by a fail(), and so alerted.
function M.alerted(err)
  return err ~= nil and err == M.last
end

function M.new(name, log)
  local function fail(msg)
    log("ERROR %s", msg)
    local full = name .. ": " .. msg
    M.last = full
    toast.show(full, { tone = "red", seconds = 4 })
    error(full, 0)
  end

  local function guarded(fn, ...)
    local ok, result = pcall(fn, ...)
    if ok then
      return true, result
    end
    if not M.alerted(result) then
      pcall(fail, "unexpected error: " .. tostring(result))
    end
    return false
  end

  return fail, guarded
end

return M
