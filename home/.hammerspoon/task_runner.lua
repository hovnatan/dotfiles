-- An external command run off Hammerspoon's thread, for a module with
-- failure.lua's fail() and guarded():
--
--   local runTask = require("task_runner").new(fail, guarded)
--   M.job = runTask({
--     path = SCRIPT, args = { "dark" }, label = "appearance.sh dark", timeout = 30,
--     done = function(code, out, err) ... end,   -- under guarded, once it exits
--     aborted = function(why) ... end,           -- optional, see below
--   })
--   M.job.running                                -- until done runs or it is given up
--   M.job.cancel()                               -- terminate it quietly (at shutdown)
--
-- A command that cannot start, runs past `timeout` seconds (and is then
-- terminated), or writes what is not UTF-8 is given up: aborted() runs, then
-- fail() names it; done never runs. Keep the job while it runs: it holds the
-- task and its timer, which Hammerspoon collects, unfinished, once nothing
-- references them. A job that has ended lets go of both: Hammerspoon keeps a
-- task's and a timer's callback until the object is collected, and these
-- callbacks hold the job, so a job still holding them was never collected,
-- nor anything its done() holds.
local M = {}

-- Capture stdout and stderr to private temp files instead of hs.task's pipe:
--   - without a stream callback, hs.task deadlocks past the 64 KB pipe buffer;
--   - with a stream callback, hs.task's readabilityHandler and terminationHandler
--     race onto the main queue, delivering empty or out-of-order output.
-- `exec` replaces /bin/sh so job.task:terminate() signals the target directly.
M.WRAPPER = 'out=$1; err=$2; shift 2; exec "$@" >"$out" 2>"$err"'

local function readAndRemove(path)
  local f = assert(io.open(path, "rb"))
  local data = f:read("a")
  f:close()
  os.remove(path)
  return data
end

function M.new(fail, guarded)
  return function(opts)
    local job = { running = true }
    local outPath, errPath = os.tmpname(), os.tmpname()
    local function cleanup()
      os.remove(outPath)
      os.remove(errPath)
    end
    local function letGo()
      job.task, job.timer = nil, nil
    end
    local function giveUp(why)
      job.running = false
      letGo()
      cleanup()
      if opts.aborted then
        opts.aborted(why)
      end
      fail(opts.label .. " " .. why)
    end

    local argv = { "-c", M.WRAPPER, "sh", outPath, errPath, opts.path }
    for _, arg in ipairs(opts.args or {}) do
      table.insert(argv, arg)
    end

    -- The wrapper's stdout is always empty; its stderr holds only the shell's
    -- own complaint when a redirect fails, which done should still see.
    job.task = hs.task.new("/bin/sh", function(code, _, shellErr)
      if not job.running then
        cleanup()
        return
      end
      job.timer:stop()
      letGo()
      local out = readAndRemove(outPath)
      local err = readAndRemove(errPath)
      if shellErr == nil or not utf8.len(out) or not utf8.len(err) then
        guarded(giveUp, string.format("wrote output that is not UTF-8 (exit %d)", code))
        return
      end
      err = err .. shellErr
      job.running = false
      guarded(opts.done, code, out, err)
    end, argv)
    if not job.task or not job.task:start() then
      giveUp("could not start (" .. opts.path .. ")")
    end
    job.timer = hs.timer.doAfter(opts.timeout, function()
      guarded(function()
        if job.running then
          job.task:terminate()
          giveUp(string.format("took over %ds", opts.timeout))
        end
      end)
    end)
    function job.cancel()
      if job.running then
        job.running = false
        job.timer:stop()
        job.task:terminate()
        letGo()
        cleanup()
      end
    end
    return job
  end
end

return M
