-- ghostty_rshot_core.lua and ghostty_rshot.lua against Hammerspoon doubles:
--
--   core unit tests   UTI filter, PNG header, ps/ssh/tmux parsing, upload args
--   module flow tests Ctrl+V passthrough, local vs direct ssh vs tmux->ssh,
--                     confirmation picker (upload / send Ctrl+V / cancel),
--                     TIFF fallback, ssh failure, timeout, concurrent guard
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

local core = require("ghostty_rshot_core")

local function eq(got, want, what)
  assert(got == want, string.format("%s: got %s, want %s", what, tostring(got), tostring(want)))
end

local function makePng(w, h)
  local function u32(n)
    local b4 = n % 256
    n = math.floor(n / 256)
    local b3 = n % 256
    n = math.floor(n / 256)
    local b2 = n % 256
    n = math.floor(n / 256)
    local b1 = n % 256
    return string.char(b1, b2, b3, b4)
  end
  return "\137PNG\r\n\26\n" .. u32(13) .. "IHDR" .. u32(w) .. u32(h) .. "fake-png-body"
end

local function fileExists(path)
  local f = io.open(path, "rb")
  if f then
    f:close()
    return true
  end
  return false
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

-- === Pure core tests =========================================================

test("hasImageUTI distinguishes screenshots/images from text and Finder files", function()
  eq(core.hasImageUTI({ "public.png", "public.tiff" }), true, "screenshot")
  eq(core.hasImageUTI({ "public.tiff", "public.html" }), true, "browser image copy")
  eq(core.hasImageUTI({ "public.utf8-plain-text" }), false, "plain text")
  eq(core.hasImageUTI({ "public.file-url", "public.tiff", "public.utf8-plain-text" }), false, "Finder file icon")
  eq(core.hasImageUTI({}), false, "empty")
  eq(core.hasImageUTI(nil), false, "nil")
end)

test("pngDimensions reads big-endian IHDR width and height", function()
  local w, h = core.pngDimensions(makePng(1920, 1080))
  eq(w, 1920, "width")
  eq(h, 1080, "height")
  eq(core.pngDimensions("not a png"), nil, "non-png")
  eq(core.pngDimensions("\137PNG\r\n\26\nshort"), nil, "truncated")
end)

test("formatBytes formats bytes, KB, and MB", function()
  eq(core.formatBytes(512), "512 B", "bytes")
  eq(core.formatBytes(2048), "2.0 KB", "small KB")
  eq(core.formatBytes(145 * 1024), "145 KB", "medium KB")
  eq(core.formatBytes(2.5 * 1024 * 1024), "2.5 MB", "MB")
end)

test("parseSshArgs extracts host and safe connection flags, drops forwards and remote cmd", function()
  local t = core.parseSshArgs(core.splitWords("ssh -t devbox tmux attach -t main"))
  eq(t.destination, "devbox", "dest")
  eq(t.displayHost, "devbox", "displayHost")
  eq(#t.sshArgs, 0, "no extra args")

  local t2 = core.parseSshArgs(
    core.splitWords(
      "/usr/bin/ssh -4 -tp2222 -l alice -i /keys/id -J bastion -L 8080:localhost:8080 -o Port=2222 -o RemoteCommand=tmux -- myvm echo hi"
    )
  )
  eq(t2.destination, "myvm", "dest after --")
  eq(t2.displayHost, "alice@myvm", "displayHost with -l")
  eq(table.concat(t2.sshArgs, " "), "-4 -p 2222 -l alice -i /keys/id -J bastion -o Port=2222", "preserved args")

  local t3 = core.parseSshArgs(core.splitWords("ssh ssh://bob@box.example:2200"))
  eq(t3.destination, "ssh://bob@box.example:2200", "uri dest")
  eq(t3.displayHost, "bob@box.example:2200", "uri displayHost")
end)

test("parseSshArgs disqualifies ProxyJump -W, tunnel-only -N, and control -O", function()
  eq(core.parseSshArgs(core.splitWords("ssh -W [target]:22 bastion")), nil, "-W")
  eq(core.parseSshArgs(core.splitWords("ssh -N -L 8080:localhost:8080 devbox")), nil, "-N")
  eq(core.parseSshArgs(core.splitWords("ssh -O check devbox")), nil, "-O")
  eq(core.parseSshArgs(core.splitWords("ssh -G devbox")), nil, "-G")
  eq(core.parseSshArgs(core.splitWords("vim ssh")), nil, "non-ssh")
end)

test("findForegroundSsh ignores background ssh and ProxyJump child", function()
  local procs = core.parsePsOutput([[
  100   99 Ss   -fish
  200  100 S    ssh bg-box
  300  100 S+   ssh -J jump target-box
  301  300 S+   ssh -W [target-box]:22 jump
]])
  local target = core.findForegroundSsh(procs)
  assert(target, "found foreground ssh")
  eq(target.destination, "target-box", "picked primary ssh over -W child and background ssh")
end)

test("findForegroundTmux and parseTmuxClients resolve custom sockets and pane tty", function()
  local procs = core.parsePsOutput([[
  100   99 Ss   fish
  150  100 S+   /Users/me/.nix-profile/bin/tmux -L claude attach -t work
]])
  local tmuxInfo = core.findForegroundTmux(procs)
  assert(tmuxInfo, "found tmux")
  eq(table.concat(tmuxInfo.socketArgs, " "), "-L claude", "socketArgs")

  local clients = "/dev/ttys000\t/dev/ttys012\n/dev/ttys001\t/dev/ttys015\n"
  eq(core.parseTmuxClients(clients, "/dev/ttys000"), "/dev/ttys012", "matched client tty")
  eq(core.parseTmuxClients(clients, "/dev/ttys999"), nil, "unknown client tty")
end)

test("buildUploadSshArgs and parseRemotePath validate output", function()
  local args = core.buildUploadSshArgs({ destination = "devbox", sshArgs = { "-p", "2222" } }, "20261130_170000.png")
  local joined = table.concat(args, " ")
  assert(joined:find("-T -o BatchMode=yes -o ClearAllForwardings=yes", 1, true), joined)
  assert(joined:find("-p 2222 -- devbox", 1, true), joined)
  assert(joined:find("20261130_170000.png", 1, true), joined)

  eq(
    core.parseRemotePath("/home/me/screenshots/20261130_170000.png\n"),
    "/home/me/screenshots/20261130_170000.png",
    "clean"
  )
  eq(
    core.parseRemotePath("motd line\n/home/me/screenshots/20261130_170000.png\r\n"),
    "/home/me/screenshots/20261130_170000.png",
    "last line"
  )
  eq(core.parseRemotePath("not a path\n"), nil, "reject non-path")
  eq(core.parseRemotePath("/home/me/foo.txt\n"), nil, "reject non-png")
end)

-- === Module flow tests against Hammerspoon doubles ===========================

local GHOSTTY = "com.mitchellh.ghostty"
local V_CODE = 9
local world

local function makeApp(bundle)
  return {
    bundleID = function()
      return bundle
    end,
    activate = function()
      table.insert(world.activated, bundle)
    end,
  }
end

local function makeKeyEvent(keyCode, mods, autorepeat)
  local flagSet = {}
  for _, m in ipairs(mods or {}) do
    flagSet[m] = true
  end
  local flags = {}
  function flags:containExactly(want)
    local seen = {}
    for _, m in ipairs(want) do
      if not flagSet[m] then
        return false
      end
      seen[m] = true
    end
    for m in pairs(flagSet) do
      if not seen[m] then
        return false
      end
    end
    return true
  end
  return {
    getKeyCode = function()
      return keyCode
    end,
    getFlags = function()
      return flags
    end,
    getProperty = function()
      return autorepeat or 0
    end,
  }
end

local function stubHs()
  local nextAlert = 0
  return {
    keycodes = { map = { v = V_CODE } },
    eventtap = {
      event = {
        types = { keyDown = "keyDown" },
        properties = { keyboardEventAutorepeat = "autorepeat" },
      },
      new = function(_, fn)
        local tap = { fn = fn, running = false }
        function tap:start()
          self.running = true
        end
        function tap:stop()
          self.running = false
        end
        function tap:isEnabled()
          return self.running
        end
        world.tap = tap
        return tap
      end,
    },
    pasteboard = {
      contentTypes = function()
        return world.utis
      end,
      readDataForUTI = function(uti)
        if uti == "public.png" then
          return world.pngData
        end
        return nil
      end,
      readImage = function()
        if not world.fallbackImage then
          return nil
        end
        return {
          saveToFile = function(_, path)
            local f = assert(io.open(path, "wb"))
            f:write(world.fallbackImage)
            f:close()
            return true
          end,
        }
      end,
    },
    application = {
      frontmostApplication = function()
        return makeApp(world.front)
      end,
      watcher = {
        activated = "activated",
        deactivated = "deactivated",
        terminated = "terminated",
        new = function(fn)
          world.onApp = fn
          return { start = function() end }
        end,
      },
    },
    window = {
      focusedWindow = function()
        return {
          screen = function()
            return "ghosttyScreen"
          end,
          frame = function()
            return { x = 0, y = 0, w = 1920, h = 1080 }
          end,
        }
      end,
    },
    screen = {
      mainScreen = function()
        return {
          frame = function()
            return { x = 0, y = 0, w = 1920, h = 1080 }
          end,
        }
      end,
    },
    alert = {
      show = function(msg, _, _, duration)
        nextAlert = nextAlert + 1
        local entry = { id = nextAlert, msg = msg, duration = duration, closed = false }
        table.insert(world.alerts, entry)
        note("alert[%d]: %s", entry.id, tostring(msg))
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
    timer = {
      doAfter = function(seconds, fn)
        local t = { seconds = seconds, fn = fn, stopped = false }
        function t:stop()
          self.stopped = true
        end
        table.insert(world.timers, t)
        return t
      end,
    },
    osascript = {
      applescript = function(src)
        table.insert(world.scripts, src)
        if src:find("focused terminal", 1, true) then
          if world.focusError then
            return false, nil, { NSLocalizedFailureReason = world.focusError }
          end
          return true, world.termId .. "\n" .. world.termTty
        elseif src:find("send key", 1, true) then
          table.insert(world.sentKeys, src)
          return true, ""
        elseif src:find("input text", 1, true) then
          table.insert(world.pastedTexts, src)
          if world.pasteError then
            return false, nil, { NSLocalizedFailureReason = world.pasteError }
          end
          return true, ""
        end
        error("unexpected AppleScript: " .. src)
      end,
    },
    execute = function(cmd)
      table.insert(world.execs, cmd)
      for pattern, reply in pairs(world.execReplies) do
        if cmd:find(pattern, 1, true) then
          return reply.out, reply.rc == 0, "exit", reply.rc
        end
      end
      return "", true, "exit", 0
    end,
    task = {
      new = function(exe, doneFn, args)
        local task = { exe = exe, done = doneFn, args = args, started = false, terminated = false }
        function task:start()
          self.started = true
          return true
        end
        function task:terminate()
          self.terminated = true
        end
        table.insert(world.tasks, task)
        return task
      end,
    },
  }
end

local function loadModule(opts)
  opts = opts or {}
  local pngData = opts.pngData
  if pngData == nil then
    pngData = makePng(1280, 720)
  elseif pngData == false then
    pngData = nil
  end
  world = {
    front = opts.front or GHOSTTY,
    utis = opts.utis or { "public.png" },
    pngData = pngData,
    fallbackImage = opts.fallbackImage,
    termId = opts.termId or "TERM-1",
    termTty = opts.termTty or "/dev/ttys010",
    execReplies = opts.execReplies or {},
    activated = {},
    alerts = {},
    timers = {},
    scripts = {},
    sentKeys = {},
    pastedTexts = {},
    execs = {},
    tasks = {},
    pickerShows = {},
  }
  for _, name in ipairs({ "ghostty_rshot", "app_watcher", "picker", "failure", "event_log" }) do
    package.loaded[name] = nil
  end
  package.preload.event_log = function()
    return {
      new = function()
        return function(fmt, ...)
          note("module: " .. fmt, ...)
        end, "/logs/ghostty_rshot"
      end,
    }
  end
  package.preload.picker = function()
    return {
      new = function(pOpts)
        local p = { onPick = pOpts.onPick, onCancel = pOpts.onCancel }
        function p:show(rows, showOpts)
          if world.pickerError then
            error(world.pickerError)
          end
          table.insert(world.pickerShows, { rows = rows, opts = showOpts })
        end
        function p:delete()
          world.pickerDeleted = true
        end
        world.picker = p
        return p
      end,
    }
  end
  _G.hs = stubHs()
  return require("ghostty_rshot")
end

local function pressCtrlV(autorepeat)
  return world.tap.fn(makeKeyEvent(V_CODE, { "ctrl" }, autorepeat))
end

local function flushDefer()
  for i = #world.timers, 1, -1 do
    if world.timers[i].seconds == 0 then
      local t = table.remove(world.timers, i)
      t.fn()
      return
    end
  end
  error("expected deferred timer")
end

test("tap starts only when Ghostty is frontmost", function()
  loadModule({ front = "com.apple.Safari" })
  eq(world.tap.running, false, "stopped when Safari front")
  world.onApp("Ghostty", "activated", makeApp(GHOSTTY))
  eq(world.tap.running, true, "started when Ghostty activated")
  world.onApp("Safari", "activated", makeApp("com.apple.Safari"))
  eq(world.tap.running, false, "stopped when Safari activated")
end)

test("passes Ctrl+V straight through when clipboard has no image", function()
  loadModule({ utis = { "public.utf8-plain-text" } })
  eq(pressCtrlV(), false, "not swallowed")
  eq(#world.timers, 0, "no deferred work")
  eq(#world.scripts, 0, "no AppleScript")
end)

test("ignores other modifiers and swallows autorepeat when image on clipboard", function()
  loadModule()
  eq(world.tap.fn(makeKeyEvent(V_CODE, { "cmd" })), false, "Cmd+V untouched")
  eq(world.tap.fn(makeKeyEvent(V_CODE, { "ctrl", "shift" })), false, "Ctrl+Shift+V untouched")
  eq(pressCtrlV(1), true, "autorepeat swallowed")
  eq(#world.timers, 0, "autorepeat schedules nothing")
end)

test("local Ghostty session passes Ctrl+V through without prompting", function()
  loadModule({
    execReplies = {
      ["-t 'ttys010'"] = { out = "100 99 Ss fish\n200 100 S+ claude\n", rc = 0 },
    },
  })
  eq(pressCtrlV(), true, "swallowed for inspection")
  flushDefer()
  eq(#world.pickerShows, 0, "no confirmation prompt")
  eq(#world.sentKeys, 1, "Ctrl+V sent to Ghostty")
  assert(world.sentKeys[1]:find('to terminal id "TERM-1"', 1, true), world.sentKeys[1])
end)

test("direct SSH session asks first, uploads on confirm, and pastes remote path", function()
  loadModule({
    execReplies = {
      ["-t 'ttys010'"] = { out = "100 99 Ss fish\n200 100 S+ ssh -p 2222 devbox tmux attach\n", rc = 0 },
    },
  })
  eq(pressCtrlV(), true, "swallowed")
  flushDefer()
  eq(#world.pickerShows, 1, "confirmation picker shown")
  local shown = world.pickerShows[1]
  eq(shown.opts.centered, true, "centered on Ghostty screen")
  eq(shown.rows[1].id, "upload", "row 1 is upload")
  eq(shown.rows[1].title, "Upload image to devbox", "row 1 names host")
  assert(shown.rows[1].detail:find("1280x720 PNG", 1, true), shown.rows[1].detail)
  eq(shown.rows[2].id, "passthrough", "row 2 is passthrough")

  world.picker.onPick("upload")
  eq(world.activated[1], GHOSTTY, "Ghostty reactivated")
  eq(#world.tasks, 1, "ssh task started")
  local task = world.tasks[1]
  eq(task.started, true, "task running")
  local tmpPath = task.args[3]
  assert(fileExists(tmpPath), "temp PNG exists while uploading")
  local uploadAlert = world.alerts[1]
  assert(uploadAlert.msg:find("Uploading image to devbox", 1, true), uploadAlert.msg)

  task.done(0, "/home/me/screenshots/20261130_170000.png\n", "")
  eq(uploadAlert.closed, true, "uploading alert closed")
  eq(fileExists(tmpPath), false, "temp PNG deleted")
  eq(#world.pastedTexts, 1, "remote path pasted into Ghostty")
  assert(
    world.pastedTexts[1]:find('input text "/home/me/screenshots/20261130_170000.png" to terminal id "TERM-1"', 1, true),
    world.pastedTexts[1]
  )
end)

test("SSH inside local tmux follows pane tty and handles cancel and passthrough", function()
  loadModule({
    utis = { "public.tiff" },
    pngData = false,
    fallbackImage = makePng(640, 480),
    execReplies = {
      ["-t 'ttys010'"] = { out = "100 99 Ss fish\n200 100 S+ tmux -L claude attach\n", rc = 0 },
      ["list-clients"] = { out = "/dev/ttys010\t/dev/ttys042\n", rc = 0 },
      ["-t 'ttys042'"] = { out = "300 1 Ss fish\n310 300 S+ ssh -l bob gpu-box\n", rc = 0 },
    },
  })
  eq(pressCtrlV(), true, "swallowed")
  flushDefer()
  eq(#world.pickerShows, 1, "picker shown for tmux->ssh")
  eq(world.pickerShows[1].rows[1].title, "Upload image to bob@gpu-box", "host from tmux pane")
  assert(world.pickerShows[1].rows[1].detail:find("640x480 PNG", 1, true), world.pickerShows[1].rows[1].detail)

  -- Cancel cleans up temp file without uploading
  local mod = package.loaded.ghostty_rshot
  local tmpPath = mod.pending.tmpPath
  assert(fileExists(tmpPath), "temp PNG written from TIFF fallback")
  world.picker.onCancel()
  eq(fileExists(tmpPath), false, "temp PNG deleted on cancel")
  eq(#world.tasks, 0, "no upload on cancel")

  -- Second press -> Send Ctrl+V passes key through without uploading
  eq(pressCtrlV(), true, "swallowed second time")
  flushDefer()
  local tmpPath2 = mod.pending.tmpPath
  world.picker.onPick("passthrough")
  eq(fileExists(tmpPath2), false, "temp PNG deleted on passthrough")
  eq(#world.sentKeys, 1, "Ctrl+V sent")
  eq(#world.tasks, 0, "no upload on passthrough")
end)

test("ssh failure alerts loudly, cleans temp file, and pastes nothing", function()
  loadModule({
    execReplies = {
      ["-t 'ttys010'"] = { out = "200 100 S+ ssh devbox\n", rc = 0 },
    },
  })
  pressCtrlV()
  flushDefer()
  world.picker.onPick("upload")
  local task = world.tasks[1]
  local tmpPath = task.args[3]
  local uploadAlert = world.alerts[1]

  task.done(255, "", "ssh: Could not resolve hostname devbox\n")
  eq(uploadAlert.closed, true, "uploading alert closed")
  eq(fileExists(tmpPath), false, "temp PNG removed")
  eq(#world.pastedTexts, 0, "nothing pasted")
  local errAlert = world.alerts[#world.alerts]
  assert(errAlert.msg:find("ssh exit 255", 1, true), errAlert.msg)
  assert(errAlert.msg:find("Could not resolve hostname", 1, true), errAlert.msg)
end)

test("upload timeout terminates ssh, cleans temp file, and alerts loudly", function()
  loadModule({
    execReplies = {
      ["-t 'ttys010'"] = { out = "200 100 S+ ssh slowbox\n", rc = 0 },
    },
  })
  pressCtrlV()
  flushDefer()
  world.picker.onPick("upload")
  local task = world.tasks[1]
  local tmpPath = task.args[3]
  local timeoutTimer = world.timers[#world.timers]
  eq(timeoutTimer.seconds, 30, "30s timeout")

  -- Concurrent Ctrl+V while uploading is blocked with a toast
  pressCtrlV()
  flushDefer()
  eq(#world.pickerShows, 1, "no second picker while upload runs")
  assert(world.alerts[#world.alerts].msg:find("already in progress", 1, true), world.alerts[#world.alerts].msg)

  timeoutTimer.fn()
  eq(task.terminated, true, "ssh terminated")
  eq(fileExists(tmpPath), false, "temp PNG deleted on timeout")
  assert(world.alerts[#world.alerts].msg:find("timed out", 1, true), world.alerts[#world.alerts].msg)
end)

test("Ghostty AppleScript failure alerts loudly instead of silently dropping Ctrl+V", function()
  loadModule()
  world.focusError = "Ghostty got an error: Can't get focused terminal"
  eq(pressCtrlV(), true, "swallowed")
  flushDefer()
  assert(#world.alerts == 1, "alerted " .. #world.alerts .. " times")
  assert(world.alerts[1].msg:find("could not query focused Ghostty terminal", 1, true), world.alerts[1].msg)
end)

test("picker:show failure cleans up the temp PNG and terminating Ghostty stops the tap", function()
  loadModule({
    execReplies = {
      ["-t 'ttys010'"] = { out = "200 100 S+ ssh devbox\n", rc = 0 },
    },
  })
  world.pickerError = "page still loading"
  pressCtrlV()
  flushDefer()
  local mod = package.loaded.ghostty_rshot
  eq(mod.pending, nil, "pending cleared after picker:show raised")

  world.front = nil
  world.onApp("Ghostty", "terminated", makeApp(GHOSTTY))
  eq(world.tap.running, false, "tap stopped when last Ghostty window terminated")
end)

scenario = "summary"
note("%d failed", failures)
os.exit(failures == 0 and 0 or 1)
