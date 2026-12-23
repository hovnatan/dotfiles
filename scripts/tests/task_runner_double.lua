-- A task_runner.lua double for the tests of modules that run commands through
-- it, keeping to the contract in task_runner.lua's header:
--
--   package.loaded.task_runner = require("task_runner_double").new(world)
--
-- Each job runTask() is given is appended to world.tasks, holding its opts'
-- path, args and label; it is started unless world.startFails is set, which
-- gives it up at once as task_runner does, once. A test ends a job with
--   job.finish(code, out, err)   -- the command exits: done(code, out, err)
--   job.timeOut()                -- past its timeout: terminated and given up
-- and either is ignored once the job has ended, as a late exit is.
local M = {}

function M.new(world)
  return {
    new = function(fail, guarded)
      return function(opts)
        local job = {
          running = true,
          started = false,
          path = opts.path,
          args = opts.args or {},
          label = opts.label,
          timeout = opts.timeout,
        }
        table.insert(world.tasks, job)
        local function giveUp(why)
          job.running = false
          if opts.aborted then
            opts.aborted(why)
          end
          fail(opts.label .. " " .. why)
        end
        function job.finish(code, out, err)
          if job.running then
            job.running = false
            guarded(opts.done, code, out, err)
          end
        end
        function job.timeOut()
          guarded(function()
            if job.running then
              job.terminated = true
              giveUp(string.format("took over %ds", opts.timeout))
            end
          end)
        end
        function job.cancel()
          if job.running then
            job.running = false
            job.terminated = true
          end
        end
        if world.startFails then
          world.startFails = false
          giveUp("could not start (" .. opts.path .. ")")
        else
          job.started = true
        end
        return job
      end
    end,
  }
end

return M
