-- An external command run off Hammerspoon's thread, for a module with
-- failure.lua's fail() and guarded():
--
--   local runTask = require("task_runner").new(fail, guarded)
--   M.job = runTask({
--     path = SCRIPT, args = { "dark" }, label = "appearance.sh dark", timeout = 30,
--     done = function(code, out, err) ... end,   -- under guarded, once it exits
--     aborted = function() ... end,              -- optional, see below
--   })
--   M.job.running                                -- until done runs or it is given up
--   M.job.cancel()                               -- terminate it quietly (at shutdown)
--
-- A command that cannot start, runs past `timeout` seconds (and is then
-- terminated), or writes what is not UTF-8 is given up: aborted() runs, then
-- fail() names it; done never runs. Keep the job while it runs: it holds the
-- task and its timer, which Hammerspoon collects, unfinished, once nothing
-- references them.
local M = {}

function M.new(fail, guarded)
  return function(opts)
    local job = { running = true }
    local out, err, undecodable = {}, {}, false
    -- Read as it comes: an hs.task with no stream callback never exits once
    -- the command fills the 64 KB pipe buffer. hs.task hands nil for output
    -- that is not UTF-8 (a stream with nothing new hands "").
    local function collect(_, o, e)
      if o == nil or e == nil then
        undecodable = true
      else
        table.insert(out, o)
        table.insert(err, e)
      end
      return true
    end
    local function giveUp(why)
      job.running = false
      if opts.aborted then
        opts.aborted()
      end
      fail(opts.label .. " " .. why)
    end

    job.task = hs.task.new(opts.path, function(code, o, e)
      if not job.running then
        return
      end
      job.timer:stop()
      collect(nil, o, e)
      if undecodable then
        guarded(giveUp, string.format("wrote output that is not UTF-8 (exit %d)", code))
        return
      end
      job.running = false
      guarded(opts.done, code, table.concat(out), table.concat(err))
    end, collect, opts.args)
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
      end
    end
    return job
  end
end

return M
