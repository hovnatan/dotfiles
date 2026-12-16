-- This Mac's light or dark, sent to the hosts Rex connects to, where Claude
-- Code's theme has nothing else to follow: Rex gives its terminals the new
-- colours, but has no hook or event for it (1.0.1), as tmux has.
--
--   local hosts = require("appearance_hosts").new(fail, guarded, log)
--   hosts.push("dark")
--
--   push --> rex hosts --json --> ssh <host> appearance.sh <mode>, each at once
--              ^    |                |
--              |    no Rex server    no connection (255), or past TIMEOUT
--              |    (4)              |
--              +---- RETRY seconds --+      hosts that have the mode are left out
--
-- One round at a time: a push during one is taken up when it ends, so an old
-- mode never lands after a new one. A host that is off is not
-- alerted, and asked until it answers; the log has when it went, each new
-- error, and when it has the mode. One whose script fails is alerted and
-- left until the next switch. A host that is itself a Mac follows its own
-- appearance and is left alone.
local rex = require("rex")

local M = {}

local RETRY = 60 -- seconds
local TIMEOUT = 30 -- seconds; a host takes about 1
local NO_SERVER, NO_CONNECTION = 4, 255 -- exit codes of rex and of ssh

-- ControlPath: a shared connection that went stale while the Mac slept hangs,
-- as ConnectTimeout does not cover it.
local SSH_OPTIONS = { "-oBatchMode=yes", "-oConnectTimeout=10", "-oServerAliveInterval=5", "-oControlPath=none" }
-- In sh, whatever the login shell there.
local REMOTE = [[sh -c '[ "$(uname)" = Darwin ] || exec ~/.dotfiles/scripts/appearance.sh %s']]

local function oneLine(text)
  return (text:gsub("%s+$", ""):gsub("%s*\n%s*", " / "))
end

function M.new(fail, guarded, log)
  local runTask = require("task_runner").new(fail, guarded)
  local wanted
  local settled = {} -- endpoint -> the mode it has, or failed at
  local unreached = {} -- endpoint or "rex hosts" -> the error last logged
  -- The round under way: its mode, commands left, and whether one is to be retried.
  local mode, waiting, missed = nil, 0, false
  -- Held so they are not garbage-collected.
  local jobs, timer = {}, nil
  local start

  local function ended()
    waiting = waiting - 1
    if waiting > 0 then
      return
    end
    if mode ~= wanted then
      start()
    elseif missed then
      timer = hs.timer.doAfter(RETRY, function()
        guarded(start)
      end)
    end
  end

  local function retry()
    missed = true
    ended()
  end

  local function notReached(what, err)
    err = oneLine(err)
    if unreached[what] ~= err then
      unreached[what] = err
      log("%s not reached, asked every %d s: %s", what, RETRY, err)
    end
    retry()
  end

  local function giveUp(why)
    ended()
    fail(why)
  end

  local function tell(endpoint)
    local args = { table.unpack(SSH_OPTIONS) }
    table.insert(args, endpoint)
    table.insert(args, string.format(REMOTE, mode))
    local label = "appearance.sh " .. mode .. " on " .. endpoint
    settled[endpoint] = nil
    table.insert(
      jobs,
      runTask({
        path = "/usr/bin/ssh",
        args = args,
        label = label,
        timeout = TIMEOUT,
        aborted = retry,
        done = function(code, out, err)
          if code == NO_CONNECTION then
            notReached(endpoint, err)
            return
          end
          unreached[endpoint] = nil
          settled[endpoint] = mode
          if code ~= 0 then
            giveUp(string.format("%s failed (exit %d): %s%s", label, code, out, err))
          end
          log("%s: %s", endpoint, mode)
          ended()
        end,
      })
    )
  end

  local function tellAll(out)
    local hosts, why = rex.hostsIn(out)
    if not hosts then
      giveUp(why)
    end
    -- The list's own count holds the round open until each host is started.
    for _, host in ipairs(hosts) do
      local ssh
      for _, endpoint in ipairs(host.endpoints) do
        ssh = ssh or endpoint:match("^ssh://.+")
      end
      if not ssh then
        log("a host with no ssh endpoint is not told: %s", hs.inspect(host.endpoints))
      elseif settled[ssh] ~= mode then
        waiting = waiting + 1
        guarded(tell, ssh)
      end
    end
    ended()
  end

  start = function()
    if timer then
      timer:stop()
      timer = nil
    end
    local cli = rex.cli()
    if not cli then
      fail("macOS knows no app " .. rex.BUNDLE_ID .. ", whose hosts are to turn " .. wanted .. ": see Brewfile")
    end
    mode, waiting, missed = wanted, 1, false
    jobs = {
      runTask({
        path = cli,
        args = rex.args("hosts", "--json"),
        label = "rex hosts",
        timeout = TIMEOUT,
        aborted = retry,
        done = function(code, out, err)
          if code == NO_SERVER then
            notReached("rex hosts", err)
            return
          end
          unreached["rex hosts"] = nil
          if code ~= 0 then
            giveUp(string.format("rex hosts failed (exit %d): %s%s", code, out, err))
          else
            tellAll(out)
          end
        end,
      }),
    }
  end

  local function push(to)
    wanted = to
    if waiting == 0 then
      start()
    end
  end

  return { push = push }
end

return M
