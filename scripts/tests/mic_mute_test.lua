-- mic_mute.lua against Hammerspoon doubles:
--
--   test --hotkey press / hold timer / release--> state, devices, menu, sound, toast
--   test --audio watcher (dev#, dIn )-----------> hotplug mute enforcement / sync
--   test --device watcher (mute, vmvc)----------> external mute sync
--   test --lock/sleep watcher-------------------> PTT re-mute safety
--
-- Runs under plain Lua in CI on Linux and macOS; live audio and Option+M
-- behaviour are checked by hand on macOS.
local repo = assert(arg[1], "pass the repo path")
package.path = repo .. "/home/.hammerspoon/?.lua;" .. package.path
local file = assert(io.open(assert(arg[2], "pass the event log path"), "a"))
file:setvbuf("line")
local scenario = "setup"
local function note(fmt, ...)
  local line = os.date("!%Y-%m-%dT%H:%M:%SZ") .. " [" .. scenario .. "] " .. string.format(fmt, ...)
  file:write(line, "\n")
  io.stdout:write(line, "\n")
  io.stdout:flush()
end

local world
local mod

local function makeDevice(opts)
  local dev = {
    _name = opts.name,
    _uid = opts.uid or opts.name,
    _muted = opts.muted, -- nil means device has no hardware mute
    _volume = opts.volume, -- nil means device has no input volume
    _failMute = opts.failMute or false,
    _failVol = opts.failVol or false,
    _callback = nil,
    _watching = false,
  }
  function dev:name()
    return self._name
  end
  function dev:uid()
    return self._uid
  end
  function dev:inputMuted()
    return self._muted
  end
  function dev:setInputMuted(val)
    if self._muted == nil or self._failMute then
      return false
    end
    self._muted = val
    return true
  end
  function dev:inputVolume()
    return self._volume
  end
  function dev:setInputVolume(val)
    if self._volume == nil or self._failVol then
      return false
    end
    self._volume = val
    return true
  end
  function dev:watcherCallback(fn)
    self._callback = fn
  end
  function dev:watcherStart()
    self._watching = true
  end
  function dev:watcherStop()
    self._watching = false
  end
  function dev:fire(eventName)
    if self._watching and self._callback then
      self._callback(self._uid, eventName)
    end
  end
  return dev
end

local function stubHs()
  local nextAlertId = 0
  return {
    alert = {
      show = function(msg, style, _, duration)
        nextAlertId = nextAlertId + 1
        local entry = { id = nextAlertId, msg = msg, style = style, duration = duration, closed = false }
        table.insert(world.alerts, entry)
        note("alert[%d]: %s (dur=%s)", entry.id, tostring(msg), tostring(duration))
        return entry.id
      end,
      closeSpecific = function(id)
        for _, a in ipairs(world.alerts) do
          if a.id == id then
            a.closed = true
          end
        end
      end,
    },
    screen = {
      mainScreen = function()
        return "mainScreen"
      end,
    },
    host = {
      interfaceStyle = function()
        return "Dark"
      end,
    },
    application = {
      frontmostApplication = function()
        return nil
      end,
    },
    styledtext = {
      defaultFonts = { menuBar = { name = "SF", size = 13 } },
      new = function(text, attrs)
        return { text = text, color = attrs and attrs.color }
      end,
    },
    canvas = {
      new = function()
        world.canvases = (world.canvases or 0) + 1
        local c = {}
        function c:minimumTextSize(st)
          return { w = #st.text * 8, h = 14 }
        end
        function c:size() end
        function c:imageFromCanvas()
          return { pillText = self[2].text.text, textColor = self[2].text.color, color = self[1].fillColor }
        end
        function c:delete() end
        return c
      end,
    },
    menubar = {
      new = function()
        local m = { title = nil, icon = nil, tooltip = nil, onClick = nil }
        function m:setTitle(t)
          self.title = t
        end
        function m:setIcon(img)
          self.icon = img
        end
        function m:setTooltip(tip)
          self.tooltip = tip
        end
        function m:setClickCallback(fn)
          self.onClick = fn
        end
        world.menu = m
        return m
      end,
    },
    sound = {
      getByName = function(name)
        if world.missingSound == name then
          return nil
        end
        local s = { name = name, vol = nil, played = false, stopped = false }
        function s:volume(v)
          self.vol = v
          return self
        end
        function s:play()
          self.played = true
          table.insert(world.sounds, self)
          return self
        end
        function s:stop()
          self.stopped = true
        end
        return s
      end,
    },
    timer = {
      secondsSinceEpoch = function()
        return world.now
      end,
      doAfter = function(seconds, fn)
        local t = { seconds = seconds, fire = fn, stopped = false }
        function t:stop()
          self.stopped = true
        end
        world.lastTimer = t
        return t
      end,
    },
    hotkey = {
      bind = function(mods, key, pressedFn, releasedFn)
        world.hotkey = { mods = mods, key = key, press = pressedFn, release = releasedFn }
        return world.hotkey
      end,
    },
    audiodevice = {
      allInputDevices = function()
        return world.devices
      end,
      defaultInputDevice = function()
        return world.devices[world.defaultIndex]
      end,
      watcher = {
        setCallback = function(fn)
          world.onAudio = fn
        end,
        start = function()
          world.audioStarted = true
        end,
      },
    },
    caffeinate = {
      watcher = {
        screensDidLock = "screensDidLock",
        systemWillSleep = "systemWillSleep",
        screensDidUnlock = "screensDidUnlock",
        new = function(fn)
          world.onLock = fn
          return { start = function() end }
        end,
      },
    },
  }
end

local function load(devices, defaultIndex)
  world = {
    now = 1000.0,
    devices = devices or { makeDevice({ name = "MacBook Mic", uid = "built-in", muted = false, volume = 80 }) },
    defaultIndex = defaultIndex or 1,
    alerts = {},
    sounds = {},
    logged = {},
  }
  for _, name in ipairs({ "mic_mute", "menubar_pill", "toast", "ui_theme", "event_log", "failure" }) do
    package.loaded[name] = nil
  end
  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          local line = string.format(fmt, ...)
          table.insert(world.logged, line)
          note("module: %s", line)
        end,
          "/logs/mic_mute"
      end,
    }
  end
  _G.hs = stubHs()
  mod = require("mic_mute")
  return mod
end

local function eq(got, want, what)
  assert(got == want, string.format("%s: got %s, want %s", what, tostring(got), tostring(want)))
end

local function lastAlert()
  return world.alerts[#world.alerts]
end

local function lastSound()
  return world.sounds[#world.sounds]
end

local failures = 0
local function test(name, fn)
  scenario = name
  local ok, err = pcall(fn)
  if ok then
    note("PASS")
  else
    failures = failures + 1
    note("FAIL: %s", tostring(err))
  end
end

test("loads live when default mic is unmuted", function()
  load({ makeDevice({ name = "MacBook Mic", muted = false }) })
  eq(mod.status().muted, false, "muted")
  eq(mod.status().talking, false, "talking")
  eq(world.menu.title, "Mic", "menu title")
  eq(world.menu.icon, nil, "menu icon")
  eq(world.hotkey.key, "m", "hotkey key")
  eq(world.hotkey.mods[1], "alt", "hotkey mod")
  assert(world.audioStarted, "audio watcher started")
  assert(world.devices[1]._watching, "default device watched")
end)

test("loads muted when default mic is already muted", function()
  load({ makeDevice({ name = "AnkerWork", muted = true }) })
  eq(mod.status().muted, true, "muted")
  eq(world.menu.title, "", "menu title cleared for pill")
  eq(world.menu.icon.pillText, "MUTE", "menu pill")
end)

test("loads cleanly when no input devices exist", function()
  load({}, 1)
  eq(mod.status().muted, false, "muted")
  eq(mod.status().device, "none", "device")
  eq(world.menu.title, "Mic: --", "menu title")
end)

test("Option+M from live mutes immediately and stays muted on release", function()
  local d1 = makeDevice({ name = "MacBook Mic", muted = false })
  local d2 = makeDevice({ name = "AnkerWork", muted = false })
  load({ d1, d2 })

  world.hotkey.press()
  eq(d1:inputMuted(), true, "d1 muted")
  eq(d2:inputMuted(), true, "d2 muted")
  eq(mod.status().muted, true, "status muted")
  eq(world.menu.icon.pillText, "MUTE", "menu pill")
  eq(lastSound().name, "Tink", "mute sound")
  eq(lastAlert().msg, "Mic muted", "mute toast")

  world.now = world.now + 1.0
  world.hotkey.release()
  eq(d1:inputMuted(), true, "still muted after release")
  eq(mod.status().muted, true, "status still muted")
  eq(#world.sounds, 1, "no second sound on release")
end)

test("Option+M quick tap from muted unmutes and stays live", function()
  local d1 = makeDevice({ name = "MacBook Mic", muted = true })
  load({ d1 })

  world.hotkey.press()
  eq(d1:inputMuted(), false, "unmuted immediately on press")
  eq(mod.status().talking, true, "talking while key held")
  eq(world.menu.icon.pillText, "TALK", "red TALK pill on press")
  eq(lastSound().name, "Pop", "unmute sound")
  eq(world.lastTimer.seconds, 0.25, "hold timer delay")

  world.now = world.now + 0.1
  world.hotkey.release()
  assert(world.lastTimer.stopped, "hold timer stopped on quick release")
  eq(d1:inputMuted(), false, "stays unmuted after tap")
  eq(mod.status().muted, false, "status live")
  eq(mod.status().talking, false, "not talking")
  eq(world.menu.title, "Mic", "menu plain title")
  eq(world.menu.icon, nil, "menu icon cleared")
  eq(lastAlert().msg, "Mic live", "live toast")
end)

test("Option+M hold from muted acts as push-to-talk and re-mutes on release", function()
  local d1 = makeDevice({ name = "MacBook Mic", muted = true })
  local d2 = makeDevice({ name = "AnkerWork", muted = true })
  load({ d1, d2 })

  world.hotkey.press()
  eq(d1:inputMuted(), false, "d1 unmuted on press")
  eq(d2:inputMuted(), false, "d2 unmuted on press")
  eq(world.menu.icon.pillText, "TALK", "TALK pill")

  world.now = world.now + 0.25
  world.lastTimer.fire()
  local pttAlert = lastAlert()
  eq(pttAlert.msg, "Push to talk", "PTT toast shown")
  eq(pttAlert.duration, 3600, "PTT toast stays up until release")

  world.now = world.now + 2.5
  world.hotkey.release()
  assert(pttAlert.closed, "PTT toast closed on release")
  eq(d1:inputMuted(), true, "d1 re-muted")
  eq(d2:inputMuted(), true, "d2 re-muted")
  eq(mod.status().muted, true, "status muted")
  eq(mod.status().talking, false, "not talking")
  eq(world.menu.icon.pillText, "MUTE", "MUTE pill restored")
  eq(lastSound().name, "Tink", "mute sound on PTT end")
  eq(lastAlert().msg, "Mic muted", "mute toast on PTT end")
end)

test("volume fallback for device without hardware mute and skips read-only virtual device", function()
  local hw = makeDevice({ name = "MacBook Mic", uid = "hw", muted = false, volume = 80 })
  local usb = makeDevice({ name = "USB Mic", uid = "usb", muted = nil, volume = 65 })
  local virt = makeDevice({ name = "Microsoft Teams Audio", uid = "virt", muted = nil, volume = nil })
  load({ hw, usb, virt })

  mod.mute()
  eq(hw:inputMuted(), true, "hw muted")
  eq(usb:inputVolume(), 0, "usb volume zeroed")

  mod.unmute()
  eq(hw:inputMuted(), false, "hw unmuted")
  eq(usb:inputVolume(), 65, "usb volume restored")
end)

test("loud failure when a controllable mic refuses to mute", function()
  local bad = makeDevice({ name = "Broken Mic", muted = false, failMute = true })
  load({ bad })

  local ok = pcall(mod.mute)
  assert(not ok, "mute should raise on hardware failure")
  eq(mod.status().muted, false, "state must not claim muted")
  assert(lastAlert().msg:find("could not mute: Broken Mic", 1, true), "alert names failed device")
end)

test("hotplugging a new mic while muted enforces mute on it", function()
  local builtIn = makeDevice({ name = "MacBook Mic", uid = "built-in", muted = true })
  load({ builtIn })

  local airpods = makeDevice({ name = "AirPods", uid = "airpods", muted = false })
  table.insert(world.devices, airpods)
  world.defaultIndex = 2
  world.onAudio("dIn ")

  eq(airpods:inputMuted(), true, "new default mic muted automatically")
  eq(mod.status().muted, true, "stays muted")
  assert(airpods._watching, "new default mic is now watched")
  assert(not builtIn._watching, "old default mic watcher stopped")
end)

test("switching to a hardware-muted default mic while live syncs state to muted", function()
  local builtIn = makeDevice({ name = "MacBook Mic", uid = "built-in", muted = false })
  load({ builtIn })

  local headset = makeDevice({ name = "AnkerWork", uid = "anker", muted = true })
  table.insert(world.devices, headset)
  world.defaultIndex = 2
  world.onAudio("dIn ")

  eq(mod.status().muted, true, "synced to muted")
  eq(world.menu.icon.pillText, "MUTE", "menu shows MUTE pill")
end)

test("external mute change on default mic syncs state and menu bar", function()
  local builtIn = makeDevice({ name = "MacBook Mic", uid = "built-in", muted = false })
  load({ builtIn })

  builtIn._muted = true
  builtIn:fire("mute")
  eq(mod.status().muted, true, "synced to muted")
  eq(world.menu.icon.pillText, "MUTE", "MUTE pill shown")
  eq(lastAlert().msg, "Mic muted (external)", "external mute toast")

  builtIn._muted = false
  builtIn:fire("mute")
  eq(mod.status().muted, false, "synced to live")
  eq(world.menu.title, "Mic", "Mic title shown")
  eq(lastAlert().msg, "Mic live (external)", "external live toast")
end)

test("menubar click toggles mute and cancels an active PTT hold", function()
  local d1 = makeDevice({ name = "MacBook Mic", muted = true })
  load({ d1 })

  world.hotkey.press()
  eq(mod.status().talking, true, "holding")

  world.menu.onClick()
  assert(world.lastTimer.stopped, "hold timer cancelled")
  eq(mod.status().talking, false, "talking cleared")
  eq(mod.status().muted, false, "toggled to live")
  eq(d1:inputMuted(), false, "device unmuted")
end)

test("screen lock during PTT hold re-mutes so mic cannot stay stuck live", function()
  local d1 = makeDevice({ name = "MacBook Mic", muted = true })
  load({ d1 })

  world.hotkey.press()
  world.now = world.now + 0.3
  world.lastTimer.fire()
  eq(d1:inputMuted(), false, "live during PTT")
  local pttAlert = lastAlert()

  world.onLock("screensDidLock")
  eq(d1:inputMuted(), true, "re-muted on lock")
  eq(mod.status().muted, true, "status muted")
  eq(mod.status().talking, false, "talking cleared")
  assert(pttAlert.closed, "PTT toast closed")
  eq(world.menu.icon.pillText, "MUTE", "MUTE pill shown")
end)

test("missed keyUp during PTT makes the next Option+M press mute instead of staying live", function()
  local d1 = makeDevice({ name = "MacBook Mic", muted = true })
  load({ d1 })

  world.hotkey.press()
  world.now = world.now + 0.3
  world.lastTimer.fire()
  eq(d1:inputMuted(), false, "live during PTT")
  eq(mod.status().talking, true, "stuck in PTT when keyUp is missed")

  -- No release arrives; user presses Option+M again to mute.
  world.hotkey.press()
  eq(d1:inputMuted(), true, "re-muted on next press")
  eq(mod.status().muted, true, "status muted")
  eq(mod.status().talking, false, "talking cleared")
  eq(world.menu.icon.pillText, "MUTE", "MUTE pill shown")
end)

test("MUTE and TALK pill images are cached across repeated toggles and use ui_theme colours", function()
  local d1 = makeDevice({ name = "MacBook Mic", muted = false })
  load({ d1 })
  local uiTheme = require("ui_theme")
  local dark = uiTheme.palette("dark")
  eq(world.canvases or 0, 0, "no canvas created while live")

  for _ = 1, 3 do
    world.hotkey.press() -- live -> muted (renders MUTE once)
    eq(world.menu.icon.color.hex, uiTheme.pill.fills.muted, "MUTE pill warm-stone fill")
    eq(world.menu.icon.textColor.hex, uiTheme.pill.text, "MUTE pill warm-cream text")
    eq(lastAlert().style.fillColor.hex, dark["shell-bg"], "Mic muted toast neutral fill")
    eq(lastAlert().style.strokeColor.hex, dark["shell-edge"], "Mic muted toast edge border")
    world.hotkey.release()
    world.hotkey.press() -- muted -> talking (renders TALK once)
    eq(world.menu.icon.color.hex, uiTheme.pill.fills.red, "TALK pill warm-vermilion fill")
    eq(world.menu.icon.textColor.hex, uiTheme.pill.text, "TALK pill warm-cream text")
    world.hotkey.release() -- talking -> live
    eq(lastAlert().style.fillColor.hex, dark["red-bg"], "Mic live toast red fill")
    eq(lastAlert().style.strokeColor.hex, dark.red, "Mic live toast red border")
  end
  eq(world.canvases, 2, "only one canvas per static pill face")
end)

test("no mic available shows an amber warning toast rather than neutral mute style", function()
  load({}, 1)
  local dark = require("ui_theme").palette("dark")
  mod.toggle()
  eq(lastAlert().msg, "No mic available", "unavailable toast")
  eq(lastAlert().style.fillColor.hex, dark["amber-bg"], "amber warning fill")
  eq(lastAlert().style.strokeColor.hex, dark.amber, "amber warning border")
end)

scenario = "summary"
note("%d failed", failures)
os.exit(failures == 0 and 0 or 1)
