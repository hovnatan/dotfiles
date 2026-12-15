-- Which machine each Rex session is on, for the HUD's Rows. A Rex window's
-- title names its session and not the server that holds it (rex.lua), and
-- the app says of no window what it shows, so every server is asked for its
-- sessions and a window's is looked up by its label:
--
--   scripts/machine_name.sh   --> this Mac's name, asked once
--   rex hosts --json          --> the hosts this Mac's Rex server knows
--   rex ls --json             --> this Mac's sessions
--   rex -S <host> ls --json   --> each host's, at its endpoint (ssh: 1 s)
--
-- A host goes by its label in Rex: label it by its Machine name
-- (scripts/machine_name.sh) and it has that machine's color in the HUD.
--
--   local sessions = require("rex_sessions").new(fail, guarded, log)
--   sessions.machines("api")  --> { "vm" }; {} for a label no server has;
--                                 { "mbp", "vm" } where two have it, which
--                                 the title cannot tell apart
--   sessions.flush()          -- once the HUD is shown
--
-- machines() answers from the last round and notes the label; flush() then
-- starts a round off Hammerspoon's thread, unless one runs, when a label
-- noted is one the last round did not have or that round began REFRESH
-- seconds ago. A round keeps each label noted that no server has, as on no
-- machine. So a session shows its machine from the opening after the one
-- that first lists it, and no server is asked while the HUD shows the
-- sessions it has shown before. The price: a label a round found on no
-- server (a host was down), or one that has since moved to another machine,
-- stays as it was found until the next round, which REFRESH brings at the
-- latest.
--
-- A host that does not answer has no sessions, and that is logged, not
-- alerted: a VM that is off is no error. This Mac's own server not answering
-- is one, and the labels are looked for again at the next flush().
local rex = require("rex")

local M = {}

local MACHINE_NAME = os.getenv("HOME") .. "/.dotfiles/scripts/machine_name.sh"
-- Hammerspoon's PATH lacks Homebrew's bin, which links to this.
local CLI_IN_APP = "/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
local REFRESH = 600
-- Seconds rex gives a server to answer, and task_runner gives rex.
local SERVER_WAIT, TIMEOUT = 5, 15

function M.new(fail, guarded, log)
  local runTask = require("task_runner").new(fail, guarded)
  local machinesOf = {}
  local thisMachine, startedAt, round
  local shown = {}

  -- A round that ends has none of its commands left running, so a command
  -- that reports is the running round's.
  local function drop()
    local jobs = round.jobs
    round = nil
    for _, job in ipairs(jobs) do
      job.cancel()
    end
  end

  local function giveUp(why)
    drop()
    fail(why)
  end

  local function run(path, args, label, andThen, mayFail)
    local job = runTask({
      path = path,
      args = args,
      label = label,
      timeout = TIMEOUT,
      aborted = drop,
      done = function(code, out, err)
        if code ~= 0 and mayFail then
          log("rex sessions: %s exited %d: %s", label, code, (err:match("[^\n]+") or ""))
          andThen(nil)
        elseif code ~= 0 then
          giveUp(string.format("%s exited %d: %s", label, code, err))
        else
          andThen(out)
        end
      end,
    })
    table.insert(round.jobs, job)
  end

  local function rexArgs(...)
    return { "--autostart=false", "--timeout", SERVER_WAIT .. "s", ... }
  end

  local function listIn(label, out, key)
    local ok, decoded = pcall(hs.json.decode, out)
    if not ok or type(decoded) ~= "table" or type(decoded[key]) ~= "table" then
      giveUp(string.format("%s wrote no %s: %s", label, key, out:sub(1, 120)))
    end
    return decoded[key]
  end

  local function finish()
    local found, sessions = {}, 0
    for label in pairs(round.shown) do
      found[label] = {}
    end
    for _, server in ipairs(round.servers) do
      for label in pairs(server.labels) do
        found[label] = found[label] or {}
        table.insert(found[label], server.machine)
        sessions = sessions + 1
      end
    end
    for _, machines in pairs(found) do
      table.sort(machines)
    end
    log(
      "rex sessions: %d labels on %d servers in %.0f ms",
      sessions,
      #round.servers,
      (hs.timer.secondsSinceEpoch() - startedAt) * 1000
    )
    machinesOf, round = found, nil
  end

  local function askServer(server)
    local args = server.host and rexArgs("-S", server.host, "ls", "--json") or rexArgs("ls", "--json")
    local label = server.host and ("rex -S " .. server.host .. " ls") or "rex ls"
    run(round.cli, args, label, function(out)
      for _, session in ipairs(out and listIn(label, out, "sessions") or {}) do
        if type(session.label) ~= "string" then
          giveUp(label .. " lists a session with no label")
        end
        server.labels[session.label] = true
      end
      round.waiting = round.waiting - 1
      if round.waiting == 0 then
        finish()
      end
    end, server.host ~= nil)
  end

  local function askServers()
    run(round.cli, rexArgs("hosts", "--json"), "rex hosts", function(out)
      round.servers = { { machine = thisMachine, labels = {} } }
      for _, entry in ipairs(listIn("rex hosts", out, "hosts")) do
        local host = type(entry.host) == "table" and entry.host.label
        if type(host) ~= "string" then
          giveUp("rex hosts lists a host with no label: " .. hs.inspect(entry))
        end
        if host == "" then
          log("rex sessions: a host with no label is not asked: %s", hs.inspect(entry.host.endpoints))
        else
          table.insert(round.servers, { machine = host, host = host, labels = {} })
        end
      end
      round.waiting = #round.servers
      for _, server in ipairs(round.servers) do
        askServer(server)
      end
    end)
  end

  local function start(labels)
    local app = hs.application.pathForBundleID(rex.BUNDLE_ID)
    if not app then
      fail("a Rex window is listed, but macOS knows no app " .. rex.BUNDLE_ID)
    end
    startedAt = hs.timer.secondsSinceEpoch()
    round = { jobs = {}, shown = labels, cli = app .. CLI_IN_APP }
    if thisMachine then
      askServers()
      return
    end
    run(MACHINE_NAME, {}, "machine_name.sh", function(out)
      thisMachine = out:match("^(%S+)\n$") or giveUp("machine_name.sh wrote no name: " .. out)
      askServers()
    end)
  end

  local function machines(label)
    shown[label] = true
    return machinesOf[label] or {}
  end

  local function flush()
    local labels = shown
    shown = {}
    if round or not next(labels) then
      return
    end
    for label in pairs(labels) do
      if not machinesOf[label] then
        start(labels)
        return
      end
    end
    if hs.timer.secondsSinceEpoch() - startedAt >= REFRESH then
      start(labels)
    end
  end

  return { machines = machines, flush = flush }
end

return M
