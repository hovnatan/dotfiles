-- An hs.task double for the Hammerspoon module tests:
--
--   hs = { task = require("hs_task_double").new(world), ... }
--
-- new(path, callback, args) appends the task to world.tasks; start() marks it
-- started, or returns false once when world.startFails is set. A test ends a
-- task by calling its callback(code, out, err). A module that runs commands
-- through task_runner.lua is tested over task_runner_double.lua instead.
local M = {}

function M.new(world)
  return {
    new = function(path, callback, args)
      assert(type(args) ~= "function", "hs_task_double: the stream form of hs.task.new is not modelled")
      local task = { path = path, callback = callback, args = args, started = false }
      function task:setEnvironment(env)
        self.env = env
        return true
      end
      function task:start()
        if world.startFails then
          world.startFails = false
          return false
        end
        self.started = true
        return self
      end
      function task:terminate()
        self.terminated = true
      end
      table.insert(world.tasks, task)
      return task
    end,
  }
end

return M
