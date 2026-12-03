-- Ctrl+V in Ghostty over SSH: upload the clipboard image to the remote host
-- (like home/.config/fish/functions/rshot.fish) after asking first, and paste
-- the remote path into the terminal.
--
--   Ctrl+V in Ghostty
--     no image on clipboard --> pass through unchanged (< 0.1 ms)
--     image on clipboard    --> swallow, inspect focused Ghostty terminal:
--       local session       --> send Ctrl+V straight to that terminal
--       ssh session (direct --> confirmation picker (picker.lua, over
--       or via local tmux)      fullscreen Ghostty without switching Spaces):
--         Upload (Enter)    --> ssh PNG to <host>:~/screenshots/<UTC>.png,
--                               prune >7d old PNGs, paste remote path
--         Send Ctrl+V       --> pass Ctrl+V through without uploading
--         Esc / focus lost  --> cancel, return focus to Ghostty
local appWatcher = require("app_watcher")
local ghostty = require("ghostty")
local core = require("ghostty_rshot_core")
local picker = require("picker")
local shortcuts = require("shortcuts_registry")
local toast = require("toast")
local uiTheme = require("ui_theme")

local M = {}

local THEME = uiTheme.themeFor(ghostty.BUNDLE_ID)
local UPLOAD_TIMEOUT = 30
local EXTRA_PATH = "$HOME/.nix-profile/bin:/opt/homebrew/bin:/usr/local/bin"

local TYPES = hs.eventtap.event.types
local AUTOREPEAT = hs.eventtap.event.properties.keyboardEventAutorepeat
local V_KEYCODE = assert(hs.keycodes.map.v, "ghostty_rshot: hs.keycodes.map.v is missing")

local log
log, M.logDir = require("event_log").new("ghostty_rshot", { console = false })
local fail, guarded = require("failure").new("ghostty_rshot", log)

local tempSeq = 0

local function trim(s)
  return type(s) == "string" and (s:match("^%s*(.-)%s*$") or "") or ""
end

local function shellQuote(s)
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function removeTemp(path)
  if path then
    os.remove(path)
  end
end

local function runAppleScript(src)
  local ok, result, raw = hs.osascript.applescript(src)
  if not ok then
    return nil,
      type(raw) == "table" and (raw.NSLocalizedFailureReason or raw.NSLocalizedDescription) or tostring(result)
  end
  return result, nil
end

local function focusedGhosttyTerminal()
  local res, err = runAppleScript([[
tell application "Ghostty"
  set t to focused terminal of selected tab of front window
  return (id of t) & linefeed & (tty of t)
end tell
]])
  if not res then
    fail("could not query focused Ghostty terminal: " .. tostring(err))
  end
  local id, tty = tostring(res):match("^([^\r\n]+)\r?\n([^\r\n]+)$")
  if not id or not tty then
    fail("unexpected Ghostty terminal response: " .. tostring(res))
  end
  return id, tty
end

local function sendCtrlV(termId)
  local escapedId = core.escapeAppleScriptString(termId)
  local _, err = runAppleScript(string.format(
    [[
tell application "Ghostty"
  send key "v" action press modifiers "control" to terminal id "%s"
  send key "v" action release modifiers "control" to terminal id "%s"
end tell
]],
    escapedId,
    escapedId
  ))
  if err then
    fail("could not pass Ctrl+V to Ghostty: " .. tostring(err))
  end
end

local function inputText(termId, text)
  local escapedText = core.escapeAppleScriptString(text)
  local escapedId = core.escapeAppleScriptString(termId)
  local _, err = runAppleScript(string.format(
    [[
tell application "Ghostty"
  input text "%s" to terminal id "%s"
end tell
]],
    escapedText,
    escapedId
  ))
  return err
end

local function psOnTty(tty)
  local short = core.shortTty(tty)
  if not short then
    fail("unexpected tty path from Ghostty: " .. tostring(tty))
  end
  local out, _, _, rc = hs.execute("/bin/ps -ww -t " .. shellQuote(short) .. " -o pid=,ppid=,stat=,args= 2>&1")
  if rc ~= 0 then
    -- A pane that just closed has no processes left on its tty.
    log("ps -t %s exited %s: %s", short, tostring(rc), trim(out))
    return {}
  end
  return core.parsePsOutput(out)
end

local function tmuxPaneTty(clientTty, tmuxInfo)
  local cmd = 'PATH="' .. EXTRA_PATH .. ':$PATH" tmux'
  for _, a in ipairs(tmuxInfo.socketArgs) do
    cmd = cmd .. " " .. shellQuote(a)
  end
  cmd = cmd .. " list-clients -F '#{client_tty}\t#{pane_tty}' 2>&1"
  local out, _, _, rc = hs.execute(cmd)
  if rc ~= 0 then
    log("tmux list-clients failed (exit %s): %s", tostring(rc), trim(out))
    return nil
  end
  return core.parseTmuxClients(out, clientTty)
end

local function detectSshTarget(tty)
  local procs = psOnTty(tty)
  local target = core.findForegroundSsh(procs)
  if target then
    return target
  end
  local tmuxInfo = core.findForegroundTmux(procs)
  if not tmuxInfo then
    return nil
  end
  local paneTty = tmuxPaneTty(tty, tmuxInfo)
  if not paneTty or paneTty == tty then
    return nil
  end
  return core.findForegroundSsh(psOnTty(paneTty))
end

local function makeTempPngPath()
  tempSeq = tempSeq + 1
  local dir = os.getenv("TMPDIR") or "/tmp"
  if dir:sub(-1) ~= "/" then
    dir = dir .. "/"
  end
  return string.format("%sghostty_rshot_%d_%d.png", dir, os.time(), tempSeq)
end

-- Writes the clipboard image to a temporary PNG file and returns
-- { path, size, w, h }, or nil if no image is available anymore.
local function saveClipboardPng()
  local path = makeTempPngPath()
  local raw = hs.pasteboard.readDataForUTI("public.png")
  if type(raw) == "string" and #raw > 0 then
    local w, h = core.pngDimensions(raw)
    if w then
      local f, err = io.open(path, "wb")
      if not f then
        fail("could not open temp PNG " .. path .. ": " .. tostring(err))
      end
      f:write(raw)
      f:close()
      return { path = path, size = #raw, w = w, h = h }
    end
  end

  local img = hs.pasteboard.readImage()
  if not img then
    return nil
  end
  if not img:saveToFile(path, false, "PNG") then
    removeTemp(path)
    fail("could not encode clipboard image as PNG")
  end
  local f, err = io.open(path, "rb")
  if not f then
    removeTemp(path)
    fail("could not read saved temp PNG: " .. tostring(err))
  end
  local header = f:read(24) or ""
  local size = f:seek("end") or 0
  f:close()
  local w, h = core.pngDimensions(header)
  return { path = path, size = size, w = w, h = h }
end

local function startUpload(pending)
  local filename = os.date("!%Y%m%d_%H%M%S") .. ".png"
  local sshArgs = core.buildUploadSshArgs(pending.target, filename)
  local shArgs = {
    "-c",
    'PATH="' .. EXTRA_PATH .. ':$PATH" exec /usr/bin/ssh "$@" < "$0"',
    pending.tmpPath,
  }
  for _, a in ipairs(sshArgs) do
    table.insert(shArgs, a)
  end

  local toastId = toast.show("Uploading image to " .. pending.target.displayHost .. "...", {
    theme = THEME,
    tone = "accent",
    screen = pending.screen,
    seconds = UPLOAD_TIMEOUT + 5,
  })
  log("uploading %s to %s as ~/screenshots/%s", core.formatBytes(pending.size), pending.target.displayHost, filename)

  local task, timer
  local function cleanup()
    if toastId then
      toast.close(toastId)
      toastId = nil
    end
    removeTemp(pending.tmpPath)
  end

  task = hs.task.new("/bin/sh", function(code, stdout, stderr)
    guarded(function()
      if M.uploadTask ~= task then
        return
      end
      M.uploadTask = nil
      if timer then
        timer:stop()
      end
      M.uploadTimer = nil
      cleanup()

      if code ~= 0 then
        local detail = trim(stderr)
        if detail == "" then
          detail = trim(stdout)
        end
        fail(
          string.format(
            "upload to %s failed (ssh exit %d)%s",
            pending.target.displayHost,
            code,
            detail ~= "" and (": " .. detail) or ""
          )
        )
      end

      local remotePath = core.parseRemotePath(stdout)
      if not remotePath then
        fail(string.format("unexpected output from %s: %s", pending.target.displayHost, trim(stdout)))
      end

      local pasteErr = inputText(pending.termId, remotePath)
      if pasteErr then
        fail(
          string.format(
            "uploaded to %s:%s but could not paste into Ghostty: %s",
            pending.target.displayHost,
            remotePath,
            tostring(pasteErr)
          )
        )
      end

      log("uploaded -> %s:%s", pending.target.displayHost, remotePath)
      toast.show("Pasted " .. pending.target.displayHost .. ":~/screenshots/" .. filename, {
        theme = THEME,
        tone = "green",
        screen = pending.screen,
        seconds = 2,
      })
    end)
  end, shArgs)

  if not task then
    cleanup()
    fail("could not create upload task")
  end

  timer = hs.timer.doAfter(UPLOAD_TIMEOUT, function()
    guarded(function()
      if M.uploadTask ~= task then
        return
      end
      M.uploadTask = nil
      M.uploadTimer = nil
      task:terminate()
      cleanup()
      fail(string.format("upload to %s timed out after %ds", pending.target.displayHost, UPLOAD_TIMEOUT))
    end)
  end)

  M.uploadTask = task
  M.uploadTimer = timer
  if not task:start() then
    M.uploadTask = nil
    M.uploadTimer = nil
    timer:stop()
    cleanup()
    fail("could not start ssh upload to " .. pending.target.displayHost)
  end
end

local function clearPending()
  if M.pending then
    removeTemp(M.pending.tmpPath)
    M.pending = nil
  end
end

M.picker = picker.new({
  onPick = function(choice)
    local pending = M.pending
    M.pending = nil
    if not pending then
      return
    end
    if pending.app then
      pending.app:activate()
    end
    if choice == "upload" then
      startUpload(pending)
    elseif choice == "passthrough" then
      removeTemp(pending.tmpPath)
      log("passthrough Ctrl+V to %s", pending.target.displayHost)
      sendCtrlV(pending.termId)
    else
      removeTemp(pending.tmpPath)
      fail("unknown picker choice: " .. tostring(choice))
    end
  end,
  onCancel = function()
    clearPending()
    log("upload cancelled")
  end,
})

local function handleCtrlV()
  local front = hs.application.frontmostApplication()
  if not front or front:bundleID() ~= ghostty.BUNDLE_ID then
    return
  end
  if M.uploadTask then
    toast.show("ghostty_rshot: upload already in progress", { theme = THEME, tone = "accent", seconds = 2 })
    return
  end

  local termId, tty = focusedGhosttyTerminal()
  if not termId then
    return
  end

  local target = detectSshTarget(tty)
  if not target then
    log("local session on %s: passing Ctrl+V through", tty)
    sendCtrlV(termId)
    return
  end

  local png = saveClipboardPng()
  if not png then
    log("clipboard image gone on %s: passing Ctrl+V through", tty)
    sendCtrlV(termId)
    return
  end

  clearPending()
  local win = hs.window.focusedWindow()
  local screen = (win and win:screen()) or hs.screen.mainScreen()
  local f = (win and win:frame()) or screen:frame()
  local at = { x = f.x + f.w / 2, y = f.y + f.h / 2 }
  M.pending = {
    termId = termId,
    target = target,
    tmpPath = png.path,
    size = png.size,
    app = front,
    screen = screen,
  }

  local dims = png.w and string.format("%dx%d PNG", png.w, png.h) or "PNG"
  local rows = {
    {
      id = "upload",
      title = "Upload image to " .. target.displayHost,
      detail = string.format("%s (%s) -> ~/screenshots/", dims, core.formatBytes(png.size)),
    },
    {
      id = "passthrough",
      title = "Send Ctrl+V",
      detail = "Pass key through to " .. target.displayHost .. " without uploading",
    },
  }
  log("asking before uploading %s (%s) to %s", dims, core.formatBytes(png.size), target.displayHost)
  local ok, err = pcall(M.picker.show, M.picker, rows, { at = at, selected = 1 })
  if not ok then
    clearPending()
    error(err, 0)
  end
end

local function onKeyDown(event)
  if event:getKeyCode() ~= V_KEYCODE then
    return false
  end
  if not event:getFlags():containExactly({ "ctrl" }) then
    return false
  end
  if not core.hasImageUTI(hs.pasteboard.contentTypes()) then
    return false
  end
  if event:getProperty(AUTOREPEAT) ~= 0 then
    return true
  end
  M.deferTimer = hs.timer.doAfter(0, function()
    guarded(handleCtrlV)
  end)
  return true
end

M.tap = hs.eventtap.new({ TYPES.keyDown }, onKeyDown)
shortcuts.register({ group = "Ghostty", keys = "⌃V", desc = "Upload clipboard image (over SSH)" })

local function update(app)
  if app and app:bundleID() == ghostty.BUNDLE_ID then
    M.tap:start()
  else
    M.tap:stop()
  end
end

local previousShutdown = hs.shutdownCallback
hs.shutdownCallback = function()
  clearPending()
  if M.uploadTimer then
    M.uploadTimer:stop()
  end
  if M.uploadTask then
    M.uploadTask:terminate()
  end
  if previousShutdown then
    previousShutdown()
  end
end

local LEAVING = {
  [hs.application.watcher.deactivated] = true,
  [hs.application.watcher.terminated] = true,
}
M.watcher = appWatcher.on(function(_, eventType, app)
  if eventType == hs.application.watcher.activated then
    update(app)
  elseif LEAVING[eventType] and M.tap:isEnabled() then
    update(hs.application.frontmostApplication())
  end
end)
update(hs.application.frontmostApplication())

return M
