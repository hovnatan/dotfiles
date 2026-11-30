-- Single hs.application.watcher fan-out shared across modules so macOS delivers
-- each app transition across the ObjC/Lua bridge once instead of per module.
local M = {}

local listeners = {}

local function dispatch(appName, eventType, app)
  for _, fn in ipairs(listeners) do
    fn(appName, eventType, app)
  end
end

function M.on(fn)
  table.insert(listeners, fn)
  if not M.watcher then
    M.watcher = hs.application.watcher.new(dispatch)
    M.watcher:start()
  end
  return M.watcher
end

return M
