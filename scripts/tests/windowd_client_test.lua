-- windowd.lua against a double of hs.ipc's message port:
--
--   test --allWindows(), focus(id)--> windowd.lua --sendMessage--> the double,
--                                                   which records the message
--                                                   and answers as told
--
-- Runs under plain Lua in CI on Linux and macOS. The daemon's side of the
-- messages is tested in its own repo (https://github.com/hovnatan/windowd).
local repo = assert(arg[1], "pass the repo path")
package.path = repo .. "/home/.hammerspoon/?.lua;" .. package.path
local logFile = assert(io.open(assert(arg[2], "pass the event log path"), "a"))
logFile:setvbuf("line")

local scenario = "setup"
local function note(fmt, ...)
  local line = os.date("!%Y-%m-%dT%H:%M:%SZ") .. " [" .. scenario .. "] " .. string.format(fmt, ...)
  logFile:write(line, "\n")
  io.stdout:write(line, "\n")
  io.stdout:flush()
end

local function eq(got, want, what)
  assert(got == want, string.format("%s: got %s, want %s", what, tostring(got), tostring(want)))
end

-- The daemon's double: `sent` is every message it got; `answer(id, body)`
-- returns what sendMessage does, 4 ms later by the clock. `ports` counts the
-- ports opened, `running` is whether one can be, `logged` is what the client
-- wrote to its caller's log.
local world

-- Decodes only the replies these tests give: the double's `answer` hands
-- over the table itself, tagged, so no JSON parser is needed here.
local replies = {}
local function json(tbl)
  local key = "reply-" .. tostring(#replies + 1)
  replies[#replies + 1] = tbl
  replies[key] = tbl
  return key
end

local function load()
  world = { sent = {}, ports = 0, running = true, valid = true, logged = {}, now = 1000 }
  world.answer = function()
    return true, json({ ok = true })
  end
  _G.hs = {
    ipc = {
      remotePort = function(name)
        eq(name, "com.hovnatan.windowd", "the port's name")
        if not world.running then
          error("failed to create new remote port")
        end
        world.ports = world.ports + 1
        return {
          isValid = function()
            return world.valid
          end,
          sendMessage = function(_, body, id, timeout)
            table.insert(world.sent, { id = id, body = body, timeout = timeout })
            world.now = world.now + 0.004
            return world.answer(id, body)
          end,
        }
      end,
    },
    timer = {
      secondsSinceEpoch = function()
        return world.now
      end,
    },
    json = {
      decode = function(text)
        if replies[text] == nil then
          error("not JSON: " .. tostring(text))
        end
        return replies[text]
      end,
    },
  }
  package.loaded.windowd = nil
  local failures = {}
  local mod = require("windowd")
  local client = mod.new(function(message)
    table.insert(failures, message)
    error(message, 0)
  end, function(fmt, ...)
    table.insert(world.logged, string.format(fmt, ...))
  end)
  return client, failures, mod
end

-- Runs fn, which must raise through fail(): the message.
local function raises(fn, failures)
  local ok, err = pcall(fn)
  assert(not ok, "expected a failure, got none")
  eq(#failures, 1, "failures alerted")
  eq(err, failures[1], "the error raised is the one alerted")
  return err
end

local function has(text, part, what)
  assert(text:find(part, 1, true), string.format("%s: %q has no %q", what, text, part))
end

local passed = 0
local function test(name, fn)
  scenario = name
  note("start")
  fn()
  passed = passed + 1
  note("pass")
end

test("allWindows sends a list and returns the windows in the daemon's order", function()
  local client = load()
  local windows = {
    { id = 7, title = "b", appBundleId = "com.example.b", appName = "B", isMinimized = false },
    { id = 3, title = "a", appBundleId = "com.example.a", appName = "A", isMinimized = true },
  }
  world.answer = function()
    return true, json({ ok = true, windows = windows, searching = false })
  end
  local got = client.allWindows()
  eq(#world.sent, 1, "messages sent")
  eq(world.sent[1].id, 1, "message id")
  eq(world.sent[1].body, "", "body")
  eq(world.sent[1].timeout, 2, "timeout")
  eq(got, windows, "the windows as sent")
  eq(got[1].id, 7, "first window")
  eq(got.searching, false, "still finding windows")
  eq(world.logged[1], "windowd: 2 windows in 4.0 ms", "the request in the caller's log")
end)

test("a list from a daemon still searching says so", function()
  local client = load()
  world.answer = function()
    return true, json({ ok = true, windows = { { id = 7 } }, searching = true })
  end
  eq(client.allWindows().searching, true, "still finding windows")
  eq(world.logged[1], "windowd: 1 windows in 4.0 ms, more still being found", "the log line")
end)

test("a list leads with the current window only when the daemon marks one", function()
  local _, _, mod = load()
  eq(mod.leadsWithCurrent({ { id = 1, isCurrent = true }, { id = 2, isCurrent = false } }), true, "marked")
  eq(mod.leadsWithCurrent({ { id = 1, isCurrent = false }, { id = 2, isCurrent = false } }), false, "none marked")
  eq(mod.leadsWithCurrent({}), false, "no windows")
end)

test("windows(bundle) keeps that app's, in order", function()
  local client = load()
  world.answer = function()
    return true,
      json({
        ok = true,
        windows = {
          { id = 1, appBundleId = "com.example.a" },
          { id = 2, appBundleId = "com.example.b" },
          { id = 3, appBundleId = "com.example.a" },
        },
        searching = false,
      })
  end
  local got = client.windows("com.example.a")
  eq(#got, 2, "windows of a")
  eq(got[1].id, 1, "first")
  eq(got[2].id, 3, "second")
end)

test("focus sends the id as an integer, whatever it came as", function()
  for _, id in ipairs({ 19321, 19321.0, "19321" }) do
    local client = load()
    client.focus(id)
    eq(world.sent[1].id, 2, "message id")
    eq(world.sent[1].body, "19321", "body for " .. type(id) .. " " .. tostring(id))
    eq(world.sent[1].timeout, 4, "timeout: the daemon's own worst case and a second")
    eq(world.logged[1], "windowd: window 19321 forward in 4 ms", "the request in the caller's log")
  end
end)

test("one port serves every call, and a daemon restarted gets a new one", function()
  local client = load()
  client.focus(1)
  client.focus(2)
  eq(world.ports, 1, "ports opened")
  world.valid = false
  client.focus(3)
  eq(world.ports, 2, "ports opened once the first went invalid")
end)

test("a daemon that is not running is raised with how to start it", function()
  local client, failures = load()
  world.running = false
  local err = raises(function()
    client.allWindows()
  end, failures)
  has(err, "listing windows failed: windowd is not running", "what")
  has(err, "launchctl kickstart -k gui/$(id -u)/com.hovnatan.windowd", "the fix")
  has(err, "Never installed on this Mac: ~/.dotfiles/scripts/setup_user_symlinks.sh", "the fix where it never ran")
end)

test("a daemon gone during the call is raised with how to start it, and the next call opens a port", function()
  local client, failures = load()
  world.answer = function()
    error("ipc port is no longer valid (early)")
  end
  local err = raises(function()
    client.focus(5)
  end, failures)
  has(err, "bringing window 5 forward failed: windowd went away (", "what")
  has(err, "ipc port is no longer valid (early)", "why")
  has(err, "launchctl kickstart -k gui/$(id -u)/com.hovnatan.windowd", "the fix")
  world.answer = function()
    return true, json({ ok = true })
  end
  client.focus(5)
  eq(world.ports, 2, "ports opened")
end)

test("a daemon that does not answer is raised", function()
  local client, failures = load()
  world.answer = function()
    return false, "timeout waiting for response"
  end
  local err = raises(function()
    client.focus(5)
  end, failures)
  has(err, "bringing window 5 forward failed: windowd did not answer within 4 s", "what")
  has(err, "(timeout waiting for response) and may still be at it", "why, and that it is not known dead")
end)

test("the daemon's own error is raised as it says it", function()
  local client, failures = load()
  world.answer = function()
    return true, json({ ok = false, error = "window 5 has closed" })
  end
  local err = raises(function()
    client.focus(5)
  end, failures)
  eq(err, "bringing window 5 forward failed: window 5 has closed", "the message")
end)

test("a reply that is no reply is raised", function()
  local older = json({ ok = true, windows = {} })
  for _, reply in ipairs({ "garbage", json({ windows = {} }), json({ ok = true }), older }) do
    local client, failures = load()
    world.answer = function()
      return true, reply
    end
    local err = raises(function()
      client.allWindows()
    end, failures)
    has(err, "listing windows failed: windowd's reply", "what")
    if reply == older then
      has(err, "An older windowd runs: update its clone and run its install.sh", "the fix for a daemon behind")
    end
  end
end)

scenario = "done"
note("%d passed", passed)
