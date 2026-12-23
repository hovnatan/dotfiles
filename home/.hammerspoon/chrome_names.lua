-- The names given to Chrome's windows (Window > Name Window), which its
-- extension API neither tells nor sets: AppleScript does both, by the window id
-- extensions see too.
--
--   local names = require("chrome_names").new(log, fail, guarded)
--   names.byId                      -> { [1234] = "gsuite" }, the named
--                                      windows as last read
--   names.ask()                     reads them anew; returns a ticket
--   names.ask({ id = 7, name = x }) names a window, then reads them
--   names.outcome(ticket)           -> nil until that has ended, then { error = nil or why }
--   names.error                     why the last one failed (nil when it did not)
--
-- They run one at a time in the order asked, so what byId holds is never older
-- than the last name set. Each is an osascript of its own: hs.osascript would
-- hold up all of Hammerspoon, for minutes while macOS asks whether it may
-- control Chrome.
local chrome = require("chrome")

local M = {}

-- Long enough to answer that question of macOS's.
local TIMEOUT = 180

-- Prints [["1234", "gsuite"], ...]. Asking a Chrome that is not running
-- for its windows would start it.
local SCRIPT = string.format(
  [[
function run([id, name]) {
  const chrome = Application("%s");
  if (!chrome.running()) return "[]";
  if (id !== undefined) chrome.windows.byId(id).givenName = name;
  return JSON.stringify(chrome.windows().map((w) => [w.id(), w.givenName()]));
}
]],
  chrome.BUNDLE_ID
)

local function parse(code, out, err)
  if code ~= 0 then
    error(
      string.format(
        "Chrome's window names: osascript exit %d: %s. If it is not authorized: System Settings > "
          .. "Privacy & Security > Automation > Hammerspoon > Google Chrome",
        code,
        err:match("^%s*(.-)%s*$")
      ),
      0
    )
  end
  local byId = {}
  for _, window in ipairs(hs.json.decode(out)) do
    local id, name = window[1], window[2]
    if name ~= "" then
      byId[assert(math.tointeger(tonumber(id)), "chrome_names: no window id: " .. tostring(id))] = name
    end
  end
  return byId
end

function M.new(log, fail, guarded)
  local runTask = require("task_runner").new(fail, guarded)
  local names = { byId = {}, error = nil }
  local queue, job = {}, nil
  local asked, ended = 0, 0
  -- By ticket, the failed alone. Kept, as several may have been given one ticket.
  local errors = {}

  local function runNext()
    local request = table.remove(queue, 1)
    if not request then
      return
    end
    local change = request.change
    local function settle(err)
      job, ended = nil, request.ticket
      names.error, errors[ended] = err, err
      runNext()
    end
    job = runTask({
      path = "/usr/bin/osascript",
      args = { "-l", "JavaScript", "-e", SCRIPT, change and string.format("%d", change.id), change and change.name },
      label = "reading Chrome's window names",
      timeout = TIMEOUT,
      aborted = function()
        settle("Chrome's window names: osascript was given up")
      end,
      done = function(...)
        local ok, result = pcall(parse, ...)
        if ok then
          names.byId = result
          log("%s", change and string.format("named window %d %q", change.id, change.name) or "read window names")
        end
        settle(not ok and result or nil)
        if not ok then
          fail(result)
        end
      end,
    })
  end

  function names.ask(change)
    local last = queue[#queue]
    if last and not last.change and not change then
      return last.ticket
    end
    asked = asked + 1
    table.insert(queue, { ticket = asked, change = change })
    if not job then
      guarded(runNext)
    end
    return asked
  end

  function names.outcome(ticket)
    return ticket <= ended and { error = errors[ticket] } or nil
  end

  return names
end

return M
