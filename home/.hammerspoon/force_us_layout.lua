-- Switch to the U.S. English keyboard whenever the Spotlight panel
-- (Cmd-Space) opens. Apps need no such help: macOS remembers the layout of
-- each (System Settings > Keyboard > Input Sources, "Automatically switch to
-- a document's input source"), but the panel takes the front app's.
local appWatcher = require("app_watcher")

local log = require("event_log").new("force_us_layout", { console = false })
local _, guarded = require("failure").new("force_us_layout", log)

local US_SOURCE_ID = "com.apple.keylayout.US"
-- Siri AI, which owns the Spotlight panel too.
local CAMPO = "com.apple.campo"

local observer, campoPid

local function useUSLayout()
  local current = hs.keycodes.currentSourceID()
  if current == US_SOURCE_ID then
    return
  end
  if not hs.keycodes.currentSourceID(US_SOURCE_ID) then
    error("macOS refused the layout " .. US_SOURCE_ID .. "; is it enabled in System Settings > Keyboard?")
  end
  log("U.S. layout, was %s", current)
end

-- The Spotlight panel opens without activating campo, so no activated event
-- fires; campo focusing a window is the one sign of it. An observer hears
-- one process only, and no launch event comes for an agent app like campo,
-- so a restarted one is looked for at each app switch.
local function followCampo()
  local campo = hs.application.applicationsForBundleID(CAMPO)[1]
  if not campo then
    log("%s is not running; looking again at the next app switch", CAMPO)
    return
  end
  local pid = campo:pid()
  if pid == campoPid then
    return
  end
  if observer then
    observer:stop()
  end
  observer = hs.axuielement.observer.new(pid)
  observer:callback(function()
    guarded(useUSLayout)
  end)
  observer:addWatcher(hs.axuielement.applicationElement(campo), "AXFocusedWindowChanged")
  observer:start()
  campoPid = pid
  log("watching %s (pid %d)", CAMPO, pid)
end

appWatcher.on(function(_, eventType)
  if eventType == hs.application.watcher.activated then
    guarded(followCampo)
  end
end)

guarded(followCampo)
