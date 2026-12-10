-- A panel_glass (scripts/macos/panel_glass.m) double for the tests of panels:
--
--   package.loaded.panel_glass = require("panel_glass_double").new(world)
--
-- attach() records its radius in world.glassRadius; each call on the backdrop
-- it returns is appended to world.calls as "backdrop:<method>", beside the
-- view's own, so a test can check their order. world.backdropAlpha holds the
-- last alpha set and world.backdropDeleted counts deletes.
local M = {}

function M.new(world)
  local function recorded(method)
    return function()
      table.insert(world.calls, "backdrop:" .. method)
    end
  end
  return {
    attach = function(_, radius)
      world.glassRadius = radius
      return {
        syncFrame = recorded("syncFrame"),
        show = recorded("show"),
        hide = recorded("hide"),
        alpha = function(_, value)
          table.insert(world.calls, "backdrop:alpha " .. value)
          world.backdropAlpha = value
        end,
        delete = function()
          table.insert(world.calls, "backdrop:delete")
          world.backdropDeleted = (world.backdropDeleted or 0) + 1
        end,
      }
    end,
  }
end

return M
