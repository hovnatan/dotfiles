-- An hs.task double for the Hammerspoon module tests:
--
--   hs = { task = require("hs_task_double").new(world), ... }
--
-- new(), in either of hs.task.new's forms ((path, callback, args) or (path,
-- callback, stream, args)), appends the task to world.tasks; start() marks it
-- started, or returns false once when world.startFails is set. A test ends a
-- task by calling its callback(code, out, err), and feeds output through
-- stream(task, out, err) when it has one.
local M = {}

function M.new(world)
  return {
    new = function(path, callback, stream, args)
      if args == nil and type(stream) ~= "function" then
        stream, args = nil, stream
      end
      local task = { path = path, callback = callback, stream = stream, args = args, started = false }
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
