-- A list to pick from, in a panel of its own: rows in, the picked row's id
-- out. No filter field, unlike hs.chooser (which always has one), and its
-- look is ours: the palette of the app it is up over (ui_theme.lua), dark or
-- light as macOS is, any size. Page and styles: picker.html.
--
--   local p = picker.new({ onPick = fn(id), onCancel = fn() })
--   p:show({ { id = "<id>", title = "~/.dotfiles", detail = "3 tabs" } },
--          { at = point, selected = 2 })   row 2 selected, centered on the
--                                             screen the point is on
--
--   show --render(rows)--> picker.html --row count--> sized, placed,
--        Hammerspoon activated, shown fully transparent
--   picker.html --"painted" (two animation frames on)--> made opaque;
--        none within REVEAL_SECONDS --> hidden, the keyboard given back, alerted
--   picker.html --"pick" (Return, Ctrl-M, click)--> hidden, onPick(id), which
--        brings forward what was picked; if it raises, the app in front
--        before is activated again
--   picker.html --"cancel" (Esc)--> hidden, the app in front before
--        activated again, onCancel()
--   panel loses the keyboard (a click elsewhere, Cmd-Tab) --> hidden,
--        onCancel(); nothing reactivated, the user went somewhere
--
-- The lifecycle (transparent until painted, the keyboard given back, ...)
-- is panel.lua's.
local M = {}

local panel = require("panel")
local uiTheme = require("ui_theme")

-- Pixels, from ui_theme.lua, matching the HUD's pane for both the page's CSS
-- (render() sets them) and the panel's height here:
-- 2 * (shell-border + pad) + rows * row.
local SIZES = uiTheme.picker.sizes
-- More rows than this scroll.
local MAX_ROWS = 12
-- Of the screen's width: a long title still fits.
local WIDTH_SHARE = 0.32

-- Every opening, pick and close is logged (event_log.lua), to the file
-- only, e.g.
--   2026-10-20T19:49:08.526Z shown: 5 rows, row 2 selected at (648, 484), 614x292; in front before: com.mitchellh.ghostty
--   2026-10-20T19:49:16.053Z closed: picked pty-ED0B8468-...
local log
log, M.logDir = require("event_log").new("picker", { console = false })

-- fail() alerts and raises; guarded() alerts what no fail() did, the
-- caller's (onPick, onCancel) included (failure.lua).
local fail, guarded = require("failure").new("picker", log)

local Picker = {}
Picker.__index = Picker

function M.new(opts)
  local self = setmetatable({
    onPick = assert(opts.onPick, "picker.new: onPick is required"),
    onCancel = opts.onCancel or function() end,
  }, Picker)
  -- The page's messages: { action = "pick", id = "<id>" } (Return, Ctrl-M, click)
  -- or { action = "cancel" } (Esc).
  self.panel = panel.new({
    name = "picker",
    log = log,
    fail = fail,
    guarded = guarded,
    handlers = {
      pick = function(body)
        self.panel:pick("picked " .. tostring(body.id), self.onPick, body.id)
      end,
      cancel = function()
        self.panel:close("cancelled")
        self.onCancel()
      end,
    },
    onDismiss = function()
      self.onCancel()
    end,
  })
  return self
end

-- Shows `rows` with row `opts.selected` (1-based) selected, in the middle
-- of the screen the point `opts.at` is on.
function Picker:show(rows, opts)
  if #rows == 0 then
    fail("nothing to pick from: no rows")
  end
  local screen = panel.screenAt(opts.at)
  if not screen then
    fail(string.format("no screen at (%.0f, %.0f)", opts.at.x, opts.at.y))
  end
  local bounds = screen:frame()
  local frame = panel.centered(
    bounds,
    math.floor(bounds.w * WIDTH_SHARE),
    2 * (SIZES["shell-border"] + SIZES.pad) + math.min(#rows, MAX_ROWS) * SIZES.row
  )

  -- The page sets the rows as text only (picker.html).
  local app = self.panel:appInFront()
  local data = {
    rows = rows,
    selected = opts.selected - 1,
    colors = uiTheme.palette(uiTheme.themeFor(app and app:bundleID()), uiTheme.appearance()),
    sizes = SIZES,
  }
  self.panel:show(data, frame, function(result)
    if result ~= #rows then
      fail(string.format("the page rendered %s rows of %d", tostring(result), #rows))
    end
    return string.format("%d rows, row %d selected", #rows, opts.selected)
  end)
end

return M
