-- Global hardware mic mute and push-to-talk on Option+M:
--
--   live   --press Option+M--> muted at once (release keeps it muted)
--   muted  --press Option+M--> live at once; release < 0.25 s stays live (tap),
--                                            hold >= 0.25 s re-mutes on release (PTT)
--
-- Mutes every controllable input device, not only macOS's default, because
-- Zoom, Teams, Slack and Chrome can hold a specific mic open independently.
-- Devices without CoreAudio mute fall back to input volume 0, restoring the
-- saved gain on unmute; read-only virtual devices are skipped. Hotplugging a
-- mic or switching the default while muted re-applies mute so a new device
-- never comes up live; an external mute change on the default mic syncs the
-- menu bar so it never lies.
--
-- Menu bar: plain "Mic" while live, red pill "MUTE" while muted, green pill
-- "TALK" while holding Option+M from muted. Click toggles. From a shell:
--   hs -q -c 'require("mic_mute").toggle()'
-- also mute(), unmute(), status().
local log = require("event_log").new("mic_mute")
local fail, guarded = require("failure").new("mic_mute", log)

local M = {}

local MOD, KEY = { "alt" }, "m"
local HOLD_DELAY = 0.25 -- seconds before a hold from muted becomes push-to-talk
local MUTE_SOUND, LIVE_SOUND, SOUND_VOLUME = "Tink", "Pop", 0.25
local TOAST_SECONDS = 0.8

local PILL_H, PILL_PAD, PILL_RADIUS = 18, 6, 5
local COLORS = {
  muted = { red = 0.8, green = 0.15, blue = 0.15, alpha = 0.9 },
  talking = { red = 0.16, green = 0.62, blue = 0.28, alpha = 0.9 },
  live = { red = 0.16, green = 0.62, blue = 0.28, alpha = 0.9 },
}

local muted = false
local press = nil -- { startedMuted, ptt, startedAt, timer } while Option+M is held
local applying = false -- true while our own setInputMuted/Volume calls run
local savedVolumes = {} -- uid -> pre-mute gain for devices without hardware mute
local unsupportedLogged = {} -- uid -> true once skipped
local watchedDev = nil
local activeSound = nil
local alertId = nil

local function defaultDeviceName()
  local dev = hs.audiodevice.defaultInputDevice()
  return dev and dev:name() or "none"
end

local function deviceUid(dev)
  return dev:uid() or dev:name()
end

-- Actual mute state of one device: boolean, or nil when it exposes neither
-- hardware mute nor input volume.
local function deviceMuted(dev)
  local m = dev:inputMuted()
  if m ~= nil then
    return m
  end
  local vol = dev:inputVolume()
  if vol ~= nil then
    return vol == 0
  end
  return nil
end

-- Apply `wantMuted` to one device. Returns true (applied), nil (device has no
-- mute or gain control), or false and a reason (control present but rejected).
local function setDeviceMuted(dev, wantMuted)
  local uid = deviceUid(dev)
  if dev:inputMuted() ~= nil then
    if dev:setInputMuted(wantMuted) then
      savedVolumes[uid] = nil
      return true
    end
    return false, "setInputMuted failed"
  end

  local vol = dev:inputVolume()
  if vol ~= nil then
    if wantMuted then
      if vol > 0 then
        savedVolumes[uid] = vol
      end
      if dev:setInputVolume(0) then
        return true
      end
      return false, "setInputVolume(0) failed"
    end
    local target = savedVolumes[uid] or (vol == 0 and 100 or vol)
    savedVolumes[uid] = nil
    if dev:setInputVolume(target) then
      return true
    end
    return false, string.format("setInputVolume(%s) failed", tostring(target))
  end

  if not unsupportedLogged[uid] then
    unsupportedLogged[uid] = true
    log("skipping input without mute or gain control: %s", dev:name())
  end
  return nil
end

-- Apply `wantMuted` across every input device. Fails loudly if any
-- controllable device refuses: silently ignoring a failure would leave the
-- user believing they are muted while an app's mic is still live.
local function applyAll(wantMuted)
  local devices = hs.audiodevice.allInputDevices() or {}
  if #devices == 0 then
    return false, "no input devices"
  end

  local applied = 0
  local failed = {}
  applying = true
  local ok, err = pcall(function()
    for _, dev in ipairs(devices) do
      local res, why = setDeviceMuted(dev, wantMuted)
      if res == true then
        applied = applied + 1
      elseif res == false then
        table.insert(failed, dev:name() .. " (" .. why .. ")")
      end
    end
  end)
  applying = false
  if not ok then
    error(err, 0)
  end

  if #failed > 0 then
    fail(string.format("could not %s: %s", wantMuted and "mute" or "unmute", table.concat(failed, ", ")))
  end
  if applied == 0 then
    return false, "no controllable input devices"
  end
  return true
end

-- --- feedback: menu bar, toast, sound -----------------------------------------

local menu = hs.menubar.new(true, "mic_mute") or fail("could not create the menu-bar item")
M.menu = menu

-- Same pill geometry as eye_breaks.lua so the menu bar items match.
local function pill(title, color)
  local text = hs.styledtext.new(title, {
    font = hs.styledtext.defaultFonts.menuBar,
    color = { white = 1 },
    paragraphStyle = { alignment = "center" },
  })
  local canvas = hs.canvas.new({ x = 0, y = 0, w = 1, h = PILL_H })
  local size = canvas:minimumTextSize(text)
  local w = math.ceil(size.w) + 2 * PILL_PAD
  canvas:size({ w = w, h = PILL_H })
  canvas[1] = {
    type = "rectangle",
    action = "fill",
    fillColor = color,
    roundedRectRadii = { xRadius = PILL_RADIUS, yRadius = PILL_RADIUS },
  }
  local y = (PILL_H - size.h) / 2 - 0.5
  canvas[2] = { type = "text", text = text, frame = { x = 0, y = y, w = w, h = size.h } }
  local image = canvas:imageFromCanvas()
  canvas:delete()
  return image
end

local shownFace = nil
local function render()
  local dev = hs.audiodevice.defaultInputDevice()
  local face
  if not dev then
    face = "none"
  elseif press and press.startedMuted then
    face = "talking"
  elseif muted then
    face = "muted"
  else
    face = "live"
  end

  if face ~= shownFace then
    if face == "muted" then
      menu:setTitle("")
      menu:setIcon(pill("MUTE", COLORS.muted), false)
    elseif face == "talking" then
      menu:setTitle("")
      menu:setIcon(pill("TALK", COLORS.talking), false)
    elseif face == "none" then
      menu:setIcon(nil)
      menu:setTitle("Mic: --")
    else
      menu:setIcon(nil)
      menu:setTitle("Mic")
    end
    shownFace = face
  end

  local stateLabel = face == "talking" and "Push to talk"
    or face == "muted" and "Muted"
    or face == "none" and "No input device"
    or "Live"
  menu:setTooltip(
    string.format("Mic: %s (%s) — click to toggle, ⌥M tap/hold", stateLabel, dev and dev:name() or "none")
  )
end

local function closeToast()
  if alertId then
    hs.alert.closeSpecific(alertId)
    alertId = nil
  end
end

local function toast(msg, kind, duration)
  closeToast()
  local style = {
    strokeColor = COLORS[kind] or COLORS.live,
    fadeInDuration = 0.05,
  }
  alertId = hs.alert.show(msg, style, hs.screen.mainScreen(), duration)
end

local function playCue(name)
  if activeSound then
    activeSound:stop()
  end
  local sound = hs.sound.getByName(name) or fail("no system sound named " .. name)
  sound:volume(SOUND_VOLUME):play()
  activeSound = sound
end

-- --- state transitions --------------------------------------------------------

local function cancelPress()
  if not press then
    return
  end
  if press.timer then
    press.timer:stop()
  end
  press = nil
end

local function setState(wantMuted, source)
  cancelPress()
  local ok, why = applyAll(wantMuted)
  if not ok then
    log("%s: %s", source, why)
    render()
    toast("No mic available", "muted", TOAST_SECONDS)
    return false
  end
  muted = wantMuted
  render()
  playCue(muted and MUTE_SOUND or LIVE_SOUND)
  toast(muted and "Mic muted" or "Mic live", muted and "muted" or "live", TOAST_SECONDS)
  log("%s: %s (%s)", source, muted and "muted" or "unmuted", defaultDeviceName())
  return true
end

function M.mute()
  return setState(true, "mute")
end

function M.unmute()
  return setState(false, "unmute")
end

function M.toggle()
  return setState(not muted, "toggle")
end

function M.status()
  return {
    muted = muted,
    talking = press ~= nil and press.startedMuted == true,
    device = defaultDeviceName(),
  }
end

-- Option+M down: live -> mute at once; muted -> unmute at once and arm the
-- hold timer so a quick release stays live while a hold re-mutes on release.
local function onPress()
  if press then
    cancelPress()
  end
  if not muted then
    local ok, why = applyAll(true)
    if not ok then
      log("hotkey: %s", why)
      render()
      toast("No mic available", "muted", TOAST_SECONDS)
      return
    end
    muted = true
    press = { startedMuted = false, ptt = false }
    render()
    playCue(MUTE_SOUND)
    toast("Mic muted", "muted", TOAST_SECONDS)
    log("hotkey: muted (%s)", defaultDeviceName())
    return
  end

  local ok, why = applyAll(false)
  if not ok then
    log("hotkey: %s", why)
    render()
    toast("No mic available", "muted", TOAST_SECONDS)
    return
  end

  local p = {
    startedMuted = true,
    ptt = false,
    startedAt = hs.timer.secondsSinceEpoch(),
  }
  p.timer = hs.timer.doAfter(HOLD_DELAY, function()
    guarded(function()
      if press ~= p then
        return
      end
      p.timer = nil
      p.ptt = true
      toast("Push to talk", "talking", 3600)
      log("ptt: active (%s)", defaultDeviceName())
    end)
  end)
  press = p
  render()
  playCue(LIVE_SOUND)
end

local function onRelease()
  local p = press
  if not p then
    return
  end
  cancelPress()
  if not p.startedMuted then
    return
  end

  if p.ptt then
    local ok, why = applyAll(true)
    if not ok then
      log("ptt end: %s", why)
    end
    muted = true
    render()
    playCue(MUTE_SOUND)
    toast("Mic muted", "muted", TOAST_SECONDS)
    log("ptt: ended after %.2f s (%s)", hs.timer.secondsSinceEpoch() - p.startedAt, defaultDeviceName())
  else
    muted = false
    render()
    toast("Mic live", "live", TOAST_SECONDS)
    log("hotkey: unmuted (%s)", defaultDeviceName())
  end
end

-- --- watchers: audio hardware, external mute, screen lock ---------------------

local function onDeviceEvent(uid, eventName)
  guarded(function()
    if applying or (eventName ~= "mute" and eventName ~= "vmvc") then
      return
    end
    if press and press.startedMuted then
      return
    end
    local dev = hs.audiodevice.defaultInputDevice()
    if not dev or deviceUid(dev) ~= uid then
      return
    end
    local actual = deviceMuted(dev)
    if actual == nil or actual == muted then
      return
    end
    muted = actual
    render()
    toast(muted and "Mic muted (external)" or "Mic live (external)", muted and "muted" or "live", TOAST_SECONDS)
    log("external %s on %s -> %s", eventName, dev:name(), muted and "muted" or "live")
  end)
end

local function watchDefaultDevice()
  if watchedDev then
    pcall(function()
      watchedDev:watcherStop()
      watchedDev:watcherCallback(nil)
    end)
    watchedDev = nil
  end
  local dev = hs.audiodevice.defaultInputDevice()
  if not dev then
    return
  end
  watchedDev = dev
  dev:watcherCallback(onDeviceEvent)
  dev:watcherStart()
end

local function onAudioEvent(eventName)
  guarded(function()
    if eventName ~= "dev#" and eventName ~= "dIn " then
      return
    end
    watchDefaultDevice()
    local talking = press and press.startedMuted
    if muted and not talking then
      local ok, why = applyAll(true)
      log("audio %s: enforced mute (%s)", eventName, ok and defaultDeviceName() or why)
    elseif not talking then
      local dev = hs.audiodevice.defaultInputDevice()
      local actual = dev and deviceMuted(dev)
      if actual == true and not muted then
        muted = true
        log("audio %s: new default %s is muted", eventName, dev:name())
      else
        log("audio %s: default is %s", eventName, defaultDeviceName())
      end
    end
    render()
  end)
end

-- If the screen locks or sleeps while Option+M is held for PTT, keyUp may
-- never arrive; re-mute so the mic cannot stay live unattended.
M.lockWatcher = hs.caffeinate.watcher.new(function(event)
  guarded(function()
    if event ~= hs.caffeinate.watcher.screensDidLock and event ~= hs.caffeinate.watcher.systemWillSleep then
      return
    end
    if press and press.startedMuted then
      cancelPress()
      applyAll(true)
      muted = true
      closeToast()
      render()
      log("screen lock/sleep during ptt: re-muted")
    end
  end)
end)
M.lockWatcher:start()

-- --- start --------------------------------------------------------------------

menu:setClickCallback(function()
  guarded(M.toggle)
end)

M.hotkey = hs.hotkey.bind(MOD, KEY, function()
  guarded(onPress)
end, function()
  guarded(onRelease)
end)

local initialDev = hs.audiodevice.defaultInputDevice()
muted = initialDev ~= nil and deviceMuted(initialDev) == true
watchDefaultDevice()
hs.audiodevice.watcher.setCallback(onAudioEvent)
hs.audiodevice.watcher.start()
render()
log("loaded: %s (%s)", muted and "muted" or "live", defaultDeviceName())

return M
