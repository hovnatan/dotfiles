-- appearance.lua with appearance_hosts.lua against Hammerspoon doubles:
--
--   test --turn("Dark")---------> the settle timer --> doubled task_runner
--   test --running(label)-------> the one job of that label under way
--   test --job.finish(code,...)-> its done
--   test --later()--------------> the retry's timer firing
--
-- That ssh reaches a host and exits 255 when it does not is checked by hand.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("ghostty_rshot_harness")
local note, eq, test = h.note, h.eq, h.test

local CLI = "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
local VM, BOX = "ssh://vm", "ssh://me@box:2200"

local world, mod

local function host(...)
  return { host = { label = "a label", endpoints = { ... } } }
end

local function stubHs()
  local function watcher()
    return { start = function() end }
  end
  return {
    host = {
      interfaceStyle = function()
        return world.style
      end,
    },
    screen = {
      mainScreen = function()
        return "mainScreen"
      end,
    },
    alert = {
      show = function(msg)
        table.insert(world.alerts, msg)
        note("alert: %s", msg)
      end,
    },
    inspect = function()
      return "{inspected}"
    end,
    json = {
      decode = function(text)
        return world.json[text] or error("not JSON: " .. text)
      end,
    },
    timer = {
      delayed = {
        new = function(_, fn)
          world.settle = fn
          return { start = function() end }
        end,
      },
      doAfter = function(seconds, fn)
        local timer = { seconds = seconds, fire = fn }
        function timer:stop()
          self.stopped = true
        end
        table.insert(world.timers, timer)
        return timer
      end,
    },
    distributednotifications = {
      new = function(fn)
        world.notify = fn
        return watcher()
      end,
    },
    caffeinate = { watcher = { systemDidWake = "wake", new = watcher } },
    application = {
      pathForBundleID = function(bundle)
        assert(bundle == "com.superlogical.rex", "asked for " .. tostring(bundle))
        return not world.noRex and "/Applications/Rex.app" or nil
      end,
    },
  }
end

-- Loaded in light, its pass at load not yet run.
local function load(opts)
  world = {
    tasks = {},
    alerts = {},
    logged = {},
    timers = {},
    style = nil,
    noRex = opts and opts.noRex,
    json = { ["{hosts}"] = { hosts = { host(VM) } } },
  }
  for _, name in ipairs({ "appearance", "appearance_hosts", "rex", "event_log", "failure" }) do
    package.loaded[name] = nil
  end
  package.loaded.task_runner = require("task_runner_double").new(world)
  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          local line = string.format(fmt, ...)
          table.insert(world.logged, line)
          note("module: %s", line)
        end,
          "/logs/appearance"
      end,
    }
  end
  _G.hs = stubHs()
  mod = require("appearance")
end

local function count(label)
  local n = 0
  for _, task in ipairs(world.tasks) do
    n = n + (task.label == label and 1 or 0)
  end
  return n
end

local function running(label)
  local found
  for _, task in ipairs(world.tasks) do
    if task.label == label and task.running then
      assert(not found, "two of " .. label .. " run at once")
      found = task
    end
  end
  return assert(found, label .. " does not run")
end

local function on(endpoint, mode)
  return "appearance.sh " .. mode .. " on " .. endpoint
end

local function turn(style)
  world.style = style
  world.notify()
  world.settle()
  local mode = style == "Dark" and "dark" or "light"
  running("appearance.sh " .. mode).finish(0, "", "")
end

local function listed()
  running("rex hosts").finish(0, "{hosts}", "")
end

local function pendingRetries()
  local pending = {}
  for _, timer in ipairs(world.timers) do
    if not timer.stopped and not timer.fired then
      table.insert(pending, timer)
    end
  end
  return pending
end

local function later()
  local pending = pendingRetries()
  eq(#pending, 1, "retries waiting")
  eq(pending[1].seconds, 60, "seconds to the retry")
  pending[1].fired = true
  pending[1].fire()
end

local UNREACHED = "ssh: connect to host vm port 22: Operation timed out\r\n"

test("a switch runs the script here and on every host", function()
  load()
  world.json["{hosts}"] = { hosts = { host(VM), host("https://box.example", BOX) } }
  turn("Dark")
  local list = running("rex hosts")
  eq(list.path, CLI, "the CLI inside Rex.app")
  eq(table.concat(list.args, " "), "--autostart=false --timeout 5s hosts --json", "starting no server")
  listed()
  local ssh = running(on(VM, "dark"))
  eq(ssh.path, "/usr/bin/ssh", "ssh")
  eq(ssh.args[#ssh.args - 1], VM, "its endpoint")
  eq(
    ssh.args[#ssh.args],
    [[sh -c '[ "$(uname)" = Darwin ] || exec ~/.dotfiles/scripts/appearance.sh dark']],
    "the command there"
  )
  assert(table.concat(ssh.args, " "):find("BatchMode=yes", 1, true), "ssh must not wait for a password")
  running(on(BOX, "dark")).finish(0, "", "")
  ssh.finish(0, "", "")
  eq(#pendingRetries(), 0, "nothing to retry")
  eq(#world.alerts, 0, "alerts")

  turn(nil)
  listed()
  running(on(VM, "light"))
  running(on(BOX, "light"))
end)

test("a host that is not reached is asked until it answers, the others not again", function()
  load()
  world.json["{hosts}"] = { hosts = { host(VM), host(BOX) } }
  turn("Dark")
  listed()
  running(on(VM, "dark")).finish(255, "", UNREACHED)
  eq(#pendingRetries(), 0, "no retry while another host is being told")
  running(on(BOX, "dark")).finish(0, "", "")
  for _ = 1, 2 do
    later()
    listed()
    running(on(VM, "dark")).finish(255, "", UNREACHED)
  end
  later()
  listed()
  running(on(VM, "dark")).finish(0, "", "")
  eq(#pendingRetries(), 0, "nothing left to retry")
  eq(count(on(VM, "dark")), 4, "asked until it answered")
  eq(count(on(BOX, "dark")), 1, "the host that had it")
  eq(#world.alerts, 0, "a host that is off is not alerted")
end)

test("a host that stays off is logged when it goes, at a new error and when it is back", function()
  load()
  turn("Dark")
  local function answer(code, err)
    listed()
    running(on(VM, "dark")).finish(code, "", err)
  end
  local before = #world.logged
  answer(255, UNREACHED)
  later()
  answer(255, UNREACHED)
  later()
  answer(255, "ssh: Could not resolve hostname vm\r\n")
  later()
  answer(0, "")
  turn(nil)
  listed()
  running(on(VM, "light")).finish(255, "", UNREACHED)
  local said = {}
  for i = before + 1, #world.logged do
    if world.logged[i]:find("ssh://vm", 1, true) then
      table.insert(said, world.logged[i])
    end
  end
  eq(
    table.concat(said, "\n"),
    table.concat({
      "ssh://vm not reached, asked every 60 s: ssh: connect to host vm port 22: Operation timed out",
      "ssh://vm not reached, asked every 60 s: ssh: Could not resolve hostname vm",
      "ssh://vm: dark",
      "ssh://vm not reached, asked every 60 s: ssh: connect to host vm port 22: Operation timed out",
    }, "\n"),
    "the log"
  )
end)

test("a switch while a retry waits replaces it", function()
  load()
  turn("Dark")
  listed()
  running(on(VM, "dark")).finish(255, "", UNREACHED)
  turn(nil)
  eq(#pendingRetries(), 0, "the retry of dark")
  listed()
  running(on(VM, "light")).finish(0, "", "")
  eq(count(on(VM, "dark")), 1, "dark")
end)

test("a switch while a host is being told waits for it, so the last one lands last", function()
  load()
  turn("Dark")
  listed()
  local dark = running(on(VM, "dark"))
  turn(nil)
  eq(count("rex hosts"), 1, "rounds while one runs")
  dark.finish(0, "", "")
  listed()
  running(on(VM, "light")).finish(0, "", "")
  eq(count("rex hosts"), 2, "rounds")
  eq(#pendingRetries(), 0, "retries")
end)

test("a host lost while it was told is told again, even of the mode it had before", function()
  load()
  turn("Dark")
  listed()
  running(on(VM, "dark")).finish(0, "", "")
  turn(nil)
  listed()
  running(on(VM, "light")).finish(255, "", UNREACHED)
  turn("Dark")
  listed()
  running(on(VM, "dark"))
end)

test("no Rex server, as at login, is retried and not alerted", function()
  load()
  turn("Dark")
  running("rex hosts").finish(4, "", "Error: no Rex server is running\n")
  eq(#world.alerts, 0, "alerts")
  later()
  listed()
  running(on(VM, "dark"))
end)

test("a script that fails on a host is alerted, and tried again at the next switch alone", function()
  load()
  turn("Dark")
  listed()
  running(on(VM, "dark")).finish(127, "", "sh: appearance.sh: not found\n")
  eq(#world.alerts, 1, "alerts")
  assert(world.alerts[1]:find("ssh://vm failed (exit 127)", 1, true), "the alert: " .. world.alerts[1])
  eq(#pendingRetries(), 0, "retries")
  turn(nil)
  listed()
  running(on(VM, "light"))
end)

test("an ssh that hangs is killed, alerted and retried", function()
  load()
  turn("Dark")
  listed()
  local ssh = running(on(VM, "dark"))
  ssh.timeOut()
  assert(ssh.terminated, "not terminated")
  eq(#world.alerts, 1, "alerts")
  later()
  listed()
  running(on(VM, "dark"))
end)

test("an ssh that cannot start leaves the other hosts told, and is retried", function()
  load()
  world.json["{hosts}"] = { hosts = { host(VM), host(BOX) } }
  turn("Dark")
  world.startFails = true
  listed()
  eq(#world.alerts, 1, "alerts")
  running(on(BOX, "dark")).finish(0, "", "")
  later()
  listed()
  running(on(VM, "dark"))
end)

test("a host list that fails or is not one is alerted, and the next switch asks again", function()
  for _, answer in ipairs({ { 1, "", "Error: boom\n" }, { 0, "nonsense", "" }, { 0, "{odd}", "" } }) do
    load()
    world.json["{odd}"] = { hosts = { { host = {} } } }
    turn("Dark")
    running("rex hosts").finish(table.unpack(answer))
    eq(#world.alerts, 1, "alerts")
    turn(nil)
    listed()
    running(on(VM, "light"))
  end
end)

test("a host with no ssh endpoint is logged and left out", function()
  load()
  world.json["{hosts}"] = { hosts = { host("https://box.example") } }
  turn("Dark")
  listed()
  eq(#world.tasks, 2, "commands: the script here and the list")
  assert(table.concat(world.logged, "\n"):find("no ssh endpoint", 1, true), "not logged")
end)

test("a Mac without Rex is alerted, and still turns itself", function()
  load({ noRex = true })
  turn("Dark")
  eq(mod.applied, "dark", "here")
  eq(#world.alerts, 1, "alerts")
  assert(world.alerts[1]:find("com.superlogical.rex", 1, true), "the alert: " .. world.alerts[1])
end)

h.finish()
