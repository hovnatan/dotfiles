-- The names given to Chrome's windows (Window > Name Window), which its
-- extension API neither tells nor sets: AppleScript does both, by the window id
-- extensions see too.
--
--   local names = require("chrome_names").new(log, fail, guarded)
--   names.byId                     -> { [1234] = "gsuite" }, the named windows as last read
--   names.ask()                    reads them anew; returns a ticket string
--   names.request(id, name)        validates and asks to read or name -> { ok = true, ticket } or nil, err
--   names.result(ticket)           -> { ok = true, ended = false | true, error, windows } or nil, err
--   names.stop()                   cancels any running osascript and clears the queue (at shutdown)
--   names.error                    why the last one failed (nil when it did not)
--
-- They run one at a time in the order asked, so what byId holds is never older
-- than the last name set. Each is an osascript of its own: hs.osascript would
-- hold up all of Hammerspoon, for minutes while macOS asks whether it may
-- control Chrome.
local chrome = require("chrome")

local M = {}

-- Reads wait long enough to answer macOS's Automation prompt. Renames expire
-- sooner so a load() that rolled back never has a late rename land afterwards.
local READ_TIMEOUT = 180
local CHANGE_TIMEOUT = 8
local MAX_NAME_BYTES = 200
local MAX_KEPT_TICKETS = 256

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

local function labelFor(change)
  return change and string.format("naming Chrome window %d", change.id) or "reading Chrome's window names"
end

function M.new(log, fail, guarded)
  local runTask = require("task_runner").new(fail, guarded)
  local names = { byId = {}, error = nil }
  -- Distinguishes tickets across Hammerspoon reloads, where counters reset.
  local generation = string.format("%x-%x", math.floor(hs.timer.secondsSinceEpoch() * 1000), math.random(0, 0xffffffff))
  local queue, job = {}, nil
  local asked = 0
  local tickets, completed = {}, {}

  local function finish(entry, err)
    entry.queued, entry.done, entry.error = false, true, err
    names.error = err
    table.insert(completed, entry.ticket)
    while #completed > MAX_KEPT_TICKETS do
      tickets[table.remove(completed, 1)] = nil
    end
  end

  local function expireQueued(entry)
    for i, item in ipairs(queue) do
      if item == entry then
        table.remove(queue, i)
        break
      end
    end
    local err = string.format(
      "Chrome's window names: %s took over %ds while waiting. "
        .. "Is macOS asking whether Hammerspoon may control Chrome?",
      labelFor(entry.change),
      CHANGE_TIMEOUT
    )
    finish(entry, err)
  end

  local function runNext()
    local entry, remaining
    while #queue > 0 do
      local candidate = table.remove(queue, 1)
      candidate.queued = false
      if candidate.deadline then
        remaining = candidate.deadline - hs.timer.secondsSinceEpoch()
        if remaining <= 0 then
          expireQueued(candidate)
        else
          entry = candidate
          break
        end
      else
        entry = candidate
        break
      end
    end
    if not entry then
      return
    end
    local change = entry.change
    local label = labelFor(change)
    local timeout = entry.deadline and math.max(1, math.ceil(remaining)) or READ_TIMEOUT
    local function settle(err)
      job = nil
      finish(entry, err)
      runNext()
    end
    job = runTask({
      path = "/usr/bin/osascript",
      args = { "-l", "JavaScript", "-e", SCRIPT, change and string.format("%d", change.id), change and change.name },
      label = label,
      timeout = timeout,
      aborted = function(why)
        local detail = string.format("Chrome's window names: %s %s", label, why or "was given up")
        if why and why:find("took over", 1, true) then
          detail = detail .. ". Is macOS asking whether Hammerspoon may control Chrome?"
        end
        settle(detail)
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
    local ticket = string.format("%s-%d", generation, asked)
    local entry = {
      ticket = ticket,
      change = change,
      deadline = change and (hs.timer.secondsSinceEpoch() + CHANGE_TIMEOUT) or nil,
      queued = true,
      done = false,
      error = nil,
    }
    tickets[ticket] = entry
    table.insert(queue, entry)
    if not job then
      guarded(runNext)
    end
    return ticket
  end

  function names.request(id, name)
    if id == nil and name == nil then
      return { ok = true, ticket = names.ask() }
    end
    if not math.tointeger(id) then
      return nil, "names.window must be a window id"
    end
    if not name or name == "" or #name > MAX_NAME_BYTES or name:find("%c") then
      return nil, string.format("a window's name must be one line of 1 to %d bytes", MAX_NAME_BYTES)
    end
    return { ok = true, ticket = names.ask({ id = math.tointeger(id), name = name }) }
  end

  function names.result(ticket)
    local entry = tickets[ticket]
    if not entry then
      return nil, string.format("unknown names ticket %q (Hammerspoon may have reloaded)", tostring(ticket))
    end
    if entry.queued and entry.deadline and hs.timer.secondsSinceEpoch() >= entry.deadline then
      expireQueued(entry)
    end
    if not entry.done then
      return { ok = true, ended = false }
    end
    local windows = {}
    for id, name in pairs(names.byId) do
      table.insert(windows, { id = id, name = name })
    end
    return { ok = true, ended = true, error = entry.error, windows = windows }
  end

  function names.stop()
    if job then
      job.cancel()
      job = nil
    end
    for _, entry in ipairs(queue) do
      entry.queued = false
    end
    queue = {}
  end

  return names
end

return M
