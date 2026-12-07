-- task_runner.lua against an hs.task double (hs_task_double.lua) and a timer
-- double: what reaches done, and what is given up instead, aborted() run and
-- fail() called. Runs under plain Lua from task_runner_test.sh.
local repo = assert(arg[1], "pass the repo path")
package.path = repo .. "/home/.hammerspoon/?.lua;" .. repo .. "/scripts/tests/?.lua;" .. package.path
local file = assert(io.open(assert(arg[2], "pass the event log path"), "a"))
file:setvbuf("line")
local scenario = "setup"
local function note(fmt, ...)
  local line = os.date("!%Y-%m-%dT%H:%M:%SZ") .. " [" .. scenario .. "] " .. string.format(fmt, ...)
  file:write(line, "\n")
  io.stdout:write(line, "\n")
  io.stdout:flush()
end

local function eq(got, want, what)
  assert(got == want, string.format("%s: got %s, want %s", what, tostring(got), tostring(want)))
end

-- world.tasks: hs_task_double's; world.timer: the last timer made;
-- world.events: what the runner called, in order.
local world
local function start(opts)
  world = { tasks = {}, events = {}, startFails = opts and opts.startFails }
  _G.hs = {
    task = require("hs_task_double").new(world),
    timer = {
      doAfter = function(seconds, fn)
        world.timer = { seconds = seconds, fire = fn }
        function world.timer:stop()
          self.stopped = true
        end
        return world.timer
      end,
    },
  }
  local function fail(msg)
    table.insert(world.events, "fail: " .. msg)
    error(msg, 0)
  end
  local function guarded(fn, ...)
    return pcall(fn, ...)
  end
  local runTask = require("task_runner").new(fail, guarded)
  local ok, job = pcall(runTask, {
    path = "/bin/cmd",
    args = { "a" },
    label = "cmd a",
    timeout = 5,
    aborted = function()
      table.insert(world.events, "aborted")
    end,
    done = function(code, out, err)
      table.insert(world.events, string.format("done %d %q %q", code, out, err))
    end,
  })
  return ok and job or nil, world.tasks[1]
end

local function events()
  return table.concat(world.events, " | ")
end

local failures = 0
local function test(name, fn)
  scenario = name
  local ok, err = pcall(fn)
  if ok then
    note("PASS")
  else
    failures = failures + 1
    note("FAIL: %s", tostring(err))
  end
end

test("streamed and final output reach done together", function()
  local job, task = start()
  eq(task.path .. " " .. task.args[1], "/bin/cmd a", "the command")
  eq(world.timer.seconds, 5, "the timeout")
  eq(task.stream(task, "out1 ", ""), true, "the stream keeps reading")
  task.stream(task, "", "err1 ")
  task.callback(0, "out2", "err2")
  eq(events(), 'done 0 "out1 out2" "err1 err2"', "events")
  eq(job.running, false, "running")
  eq(world.timer.stopped, true, "the timeout stopped")
end)

test("a command past its timeout is terminated and given up; its late end ignored", function()
  local job, task = start()
  world.timer.fire()
  eq(task.terminated, true, "terminated")
  eq(job.running, false, "running")
  eq(events(), "aborted | fail: cmd a took over 5s", "events")
  task.callback(15, "", "")
  eq(#world.events, 2, "events after the late end")
end)

test("a command that cannot start is given up", function()
  local job = start({ startFails = true })
  eq(job, nil, "the run raised")
  eq(events(), "aborted | fail: cmd a could not start (/bin/cmd)", "events")
end)

test("output that is not UTF-8 is given up, not handed on in part", function()
  local job, task = start()
  task.stream(task, nil, "")
  task.callback(0, "rest", "")
  eq(events(), "aborted | fail: cmd a wrote output that is not UTF-8 (exit 0)", "events")
  eq(job.running, false, "running")
end)

test("a cancelled command is terminated quietly", function()
  local job, task = start()
  job.cancel()
  eq(task.terminated, true, "terminated")
  eq(world.timer.stopped, true, "the timeout stopped")
  task.callback(15, "", "")
  world.timer.fire()
  eq(events(), "", "events")
end)

scenario = "summary"
note("%d failed", failures)
os.exit(failures == 0 and 0 or 1)
