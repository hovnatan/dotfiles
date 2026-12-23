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

local function fileExists(path)
  local f = io.open(path, "rb")
  if f then
    f:close()
    return true
  end
  return false
end

-- task_runner launches /bin/sh -c WRAPPER sh <out> <err> <path> <args...>.
local function outPath(task)
  return task.args[4]
end
local function errPath(task)
  return task.args[5]
end

local function writeFile(path, data)
  local f = assert(io.open(path, "wb"))
  f:write(data)
  f:close()
end

-- The command exits having written `out` and `err` through the wrapper; the
-- shell itself writes `shellErr` (only when a redirect fails).
local function exit(task, code, out, err, shellErr)
  writeFile(outPath(task), out)
  writeFile(errPath(task), err)
  task.callback(code, "", shellErr or "")
end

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
    aborted = function(why)
      table.insert(world.events, "aborted: " .. tostring(why))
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

test("stdout and stderr reach done via temp files, and temp files are removed", function()
  local job, task = start()
  local runner = require("task_runner")
  eq(task.path .. " " .. task.args[1] .. " " .. task.args[3], "/bin/sh -c sh", "run through the shell")
  eq(task.args[2], runner.WRAPPER, "the wrapper")
  eq(task.args[6] .. " " .. task.args[7] .. " " .. tostring(task.args[8]), "/bin/cmd a nil", "the command")
  eq(world.timer.seconds, 5, "the timeout")
  exit(task, 0, "out1 out2", "err1 err2")
  eq(events(), 'done 0 "out1 out2" "err1 err2"', "events")
  eq(job.running, false, "running")
  eq(world.timer.stopped, true, "the timeout stopped")
  eq(fileExists(outPath(task)), false, "stdout temp file cleaned up")
  eq(fileExists(errPath(task)), false, "stderr temp file cleaned up")
end)

test("the shell's own complaint reaches done after the command's stderr", function()
  start()
  exit(world.tasks[1], 1, "", "", "sh: /nope/out: No such file or directory")
  eq(events(), 'done 1 "" "sh: /nope/out: No such file or directory"', "events")
end)

test("output past the 64 KB pipe buffer reaches done intact", function()
  local job, task = start()
  local big = string.rep("x", 100000)
  exit(task, 0, big, "")
  eq(events(), string.format("done 0 %q %q", big, ""), "100 KB stdout delivered intact")
  eq(job.running, false, "running")
  eq(fileExists(outPath(task)), false, "stdout temp file cleaned up")
end)

test("the /bin/sh wrapper captures stdout, stderr, spaced args, and exit status end to end", function()
  local runner = require("task_runner")
  local outFile = "/tmp/hs_task_wrapper_test.out"
  local errFile = "/tmp/hs_task_wrapper_test.err"
  os.remove(outFile)
  os.remove(errFile)
  local cmd = string.format(
    "/bin/sh -c '%s' sh %s %s /bin/sh -c 'printf \"%%s\" \"$1\"; printf \"%%s\" \"$2\" >&2; exit 7' sh 'hello world' 'err msg'",
    runner.WRAPPER,
    outFile,
    errFile
  )
  local ok, why, code = os.execute(cmd)
  eq(ok, nil, "non-zero exit status propagates")
  eq(why, "exit", "exited normally")
  eq(code, 7, "exit code 7 preserved")
  local fo = assert(io.open(outFile, "rb"))
  local out = fo:read("a")
  fo:close()
  local fe = assert(io.open(errFile, "rb"))
  local err = fe:read("a")
  fe:close()
  os.remove(outFile)
  os.remove(errFile)
  eq(out, "hello world", "stdout captured with spaced arg intact")
  eq(err, "err msg", "stderr captured with spaced arg intact")
end)

test("a command past its timeout is terminated, cleans up temp files, and ignores its late end", function()
  local job, task = start()
  eq(fileExists(outPath(task)), true, "temp file made before the run")
  world.timer.fire()
  eq(task.terminated, true, "terminated")
  eq(job.running, false, "running")
  eq(fileExists(outPath(task)), false, "temp file removed on timeout")
  eq(events(), "aborted: took over 5s | fail: cmd a took over 5s", "events")
  exit(task, 15, "late", "late err")
  eq(fileExists(outPath(task)), false, "late temp file cleaned up too")
  eq(fileExists(errPath(task)), false, "late err file cleaned up too")
  eq(#world.events, 2, "events after the late end")
end)

test("a command that cannot start is given up", function()
  local job = start({ startFails = true })
  eq(job, nil, "the run raised")
  eq(events(), "aborted: could not start (/bin/cmd) | fail: cmd a could not start (/bin/cmd)", "events")
end)

test("output that is not UTF-8 is given up, not handed on in part", function()
  local job, task = start()
  exit(task, 0, "mouse\xa8rest", "")
  eq(
    events(),
    "aborted: wrote output that is not UTF-8 (exit 0) | fail: cmd a wrote output that is not UTF-8 (exit 0)",
    "events"
  )
  eq(job.running, false, "running")
  eq(fileExists(outPath(task)), false, "temp file cleaned up on UTF-8 failure")
end)

test("a cancelled command is terminated quietly and cleans up temp files", function()
  local job, task = start()
  eq(fileExists(outPath(task)), true, "temp file made before the run")
  job.cancel()
  eq(task.terminated, true, "terminated")
  eq(world.timer.stopped, true, "the timeout stopped")
  eq(fileExists(outPath(task)), false, "temp file cleaned up on cancel")
  exit(task, 15, "", "")
  world.timer.fire()
  eq(fileExists(outPath(task)), false, "late temp file cleaned up after cancel")
  eq(events(), "", "events")
end)

-- In Hammerspoon a task or a timer the job holds is never collected, nor the
-- job with it (task_runner.lua says why); the doubles, plain tables, cannot
-- show that, only that the job lets go.
test("a job holds its task and its timer while it runs, and neither once it has ended", function()
  local function held(job)
    return string.format("task %s, timer %s", job.task ~= nil, job.timer ~= nil)
  end
  local ends = {
    ["the command exits"] = function(_, task)
      exit(task, 0, "out", "")
    end,
    ["it writes what is not UTF-8"] = function(_, task)
      exit(task, 0, "mouse\xa8rest", "")
    end,
    ["it runs past its timeout"] = function()
      world.timer.fire()
    end,
    ["it is cancelled"] = function(job)
      job.cancel()
    end,
  }
  for how, finish in pairs(ends) do
    local job, task = start()
    eq(held(job), "task true, timer true", "running, before " .. how)
    finish(job, task)
    eq(job.running, false, "ended: " .. how)
    eq(held(job), "task false, timer false", "after " .. how)
  end
end)

scenario = "summary"
note("%d failed", failures)
os.exit(failures == 0 and 0 or 1)
