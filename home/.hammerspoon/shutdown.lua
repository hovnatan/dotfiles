-- hs.shutdownCallback, which Hammerspoon calls on a reload or a quit, is one
-- slot. M.add puts `fn` in front of what is in it, so the last one added runs
-- first:
--
--   require("shutdown").add(function() tap:stop() end)
local M = {}

function M.add(fn)
  local previous = hs.shutdownCallback
  hs.shutdownCallback = function()
    fn()
    if previous then
      previous()
    end
  end
end

return M
