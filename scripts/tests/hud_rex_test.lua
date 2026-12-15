-- A Rex window's Row (rex.lua, rex_sessions.lua and hud_rows.lua, wired into
-- hud.lua): its title cut down to its session, and the machine that session
-- is on, which every Rex server is asked for off the HUD's thread, as an
-- Emblem or a tag. Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, loadMod, test = h.eq, h.loadMod, h.test
local GHOSTTY_APP = d.GHOSTTY_APP

local CLI = "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
local POINT = { x = 800, y = 400 }

local function rexWindow(id, title)
  return { id = id, title = title, appBundleId = "com.superlogical.rex", appName = "Rex", lastFocusOrder = id }
end

-- The command labelled `label` that still runs, nil if none does.
local function find(label)
  local found
  for _, job in ipairs(d.world.tasks) do
    if job.label == label and job.running then
      assert(not found, "two run as " .. label)
      found = job
    end
  end
  return found
end

local function running(label)
  return find(label) or error("none runs as " .. label)
end

local function count(label)
  local n = 0
  for _, job in ipairs(d.world.tasks) do
    n = n + (job.label == label and 1 or 0)
  end
  return n
end

local function sessions(...)
  local list = {}
  for _, label in ipairs({ ... }) do
    table.insert(list, { session_id = "session:" .. label, label = label })
  end
  return { sessions = list }
end

-- Answers the round that runs: this Mac's server exiting `mineCode`, the
-- host's `theirsCode`, 0 where not given.
local function answerRound(mineCode, theirsCode)
  mineCode, theirsCode = mineCode or 0, theirsCode or 0
  local name = find("machine_name.sh")
  if name then
    name.finish(0, "mbp\n", "")
  end
  running("rex hosts").finish(0, "{hosts}", "")
  running("rex -S vm-8cpu ls").finish(theirsCode, theirsCode == 0 and "{theirs}" or "", "Error: no such host\nmore")
  running("rex ls").finish(mineCode, mineCode == 0 and "{mine}" or "", "Error: no server\n")
end

-- How a Row says where its window is: "title | Emblem | tags".
local function shown(row)
  local tags = {}
  for _, tag in ipairs(row.tags) do
    table.insert(tags, tag.text)
  end
  return string.format("%s | %s | %s", row.title, row.emblem and row.emblem.text or "-", table.concat(tags, ","))
end

local WINDOWS = {
  rexWindow(401, "Review PR - dotfiles"),
  rexWindow(402, "fish ~ - backend"),
  rexWindow(403, "fish: ~/work - shared"),
  rexWindow(404, "Settings - Panes"),
}

local function loadWithRex()
  local mod = loadMod({
    frontApp = GHOSTTY_APP,
    underPid = 10,
    localConfig = { machine_colors = { ["mbp"] = "#34c759" } },
    windows = { table.unpack(WINDOWS) },
  })
  -- Rex's servers: this Mac, "mbp", and the host "vm-8cpu", each with a
  -- session of its own and one both label "shared".
  d.world.jsonDecodeMap = {
    ["{hosts}"] = { hosts = { { host = { label = "vm-8cpu", endpoints = { "ssh://vm-8cpu" } } } } },
    ["{mine}"] = sessions("dotfiles", "shared"),
    ["{theirs}"] = sessions("backend", "shared"),
  }
  return mod
end

local function rows()
  return d.world.lastPayload.panes.all_windows.rows
end

test("a Rex window is titled by its session, and one that shows no session keeps its title", function()
  local rex = require("rex")
  for raw, session in pairs({
    ["Review PR - dotfiles"] = "dotfiles",
    ["fish: ~/work - a.b - dotfiles"] = "dotfiles",
    [" - dotfiles"] = "dotfiles",
    ["Settings - my session"] = false,
    ["Settings - Panes"] = false,
    ["Rex Diagnostics"] = false,
    ["dotfiles"] = false,
    ["Review PR -  "] = false,
    [""] = false,
  }) do
    eq(rex.sessionOfTitle(raw) or false, session, "session of " .. string.format("%q", raw))
  end

  local mod = loadWithRex()
  mod.open(POINT, GHOSTTY_APP)
  eq(shown(rows()[1]), "dotfiles | - | ", "the session, without its tab's title, and no machine before any is known")
  eq(shown(rows()[3]), "shared | - | ", "the machine a tab's title names is the tab's, not the session's")
  eq(shown(rows()[4]), "Settings - Panes | - | ", "the settings window keeps its title")
  eq(rows()[1].app, "Rex", "carries appName for Search")
  eq(shown(d.world.lastPayload.panes.rex_windows.rows[1]), "dotfiles | - | ", "and so in Rex's own Pane")
end)

test("no Rex server is asked while no window shows a Rex session", function()
  local mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10 })
  mod.open(POINT, GHOSTTY_APP)
  mod = loadMod({ frontApp = GHOSTTY_APP, underPid = 10, windows = { rexWindow(404, "Settings - Panes") } })
  mod.open(POINT, GHOSTTY_APP)
  eq(count("machine_name.sh") + count("rex hosts"), 0, "nothing asked")
end)

test("a Rex session's machine is asked of every server and marks its Row from the next opening", function()
  local mod = loadWithRex()
  mod.open(POINT, GHOSTTY_APP)

  local name = running("machine_name.sh")
  eq(name.path:sub(-#"/.dotfiles/scripts/machine_name.sh"), "/.dotfiles/scripts/machine_name.sh", "this Mac's name")
  eq(count("rex hosts"), 0, "the hosts wait for it")
  name.finish(0, "mbp\n", "")

  local hosts = running("rex hosts")
  eq(hosts.path, CLI, "the CLI inside Rex.app")
  eq(table.concat(hosts.args, " "), "--autostart=false --timeout 5s hosts --json", "its hosts, starting no server")
  hosts.finish(0, "{hosts}", "")

  eq(table.concat(running("rex ls").args, " "), "--autostart=false --timeout 5s ls --json", "this Mac's sessions")
  eq(
    table.concat(running("rex -S vm-8cpu ls").args, " "),
    "--autostart=false --timeout 5s -S vm-8cpu ls --json",
    "and the host's, at once"
  )
  running("rex -S vm-8cpu ls").finish(0, "{theirs}", "")
  mod.open(POINT, GHOSTTY_APP)
  eq(shown(rows()[1]), "dotfiles | - | ", "nothing is known until every server has answered")
  running("rex ls").finish(0, "{mine}", "")

  mod.open(POINT, GHOSTTY_APP)
  eq(shown(rows()[1]), "dotfiles | mbp | ", "this Mac's session: its Emblem, the machine having a color")
  eq(shown(rows()[2]), "backend | - | vm-8cpu", "the host's: a tag by its label in Rex, having none")
  eq(shown(rows()[3]), "shared | - | mbp / vm-8cpu", "a label both have: both, the title not telling them apart")
  eq(shown(rows()[4]), "Settings - Panes | - | ", "the settings window is on no machine")
  d.world.now = d.world.now + 599
  mod.open(POINT, GHOSTTY_APP)
  eq(count("rex hosts"), 1, "no server is asked again for sessions shown before")
  eq(#d.world.alerts, 0, "nothing alerted")

  d.world.now = d.world.now + 1
  mod.open(POINT, GHOSTTY_APP)
  eq(count("rex hosts"), 2, "but 10 minutes after the last round began")
  eq(count("machine_name.sh"), 1, "this Mac's name asked once")
  d.world.now = d.world.now + 600
  mod.open(POINT, GHOSTTY_APP)
  eq(count("rex hosts"), 2, "and not while a round runs")
end)

test("a session not shown before is asked for at once, and one no server has not again", function()
  local mod = loadWithRex()
  mod.open(POINT, GHOSTTY_APP)
  answerRound()

  table.insert(d.world.windows, rexWindow(405, "fish ~ - scratch"))
  table.insert(d.world.windows, rexWindow(406, "fish ~ - gone"))
  d.world.jsonDecodeMap["{theirs}"] = sessions("backend", "shared", "scratch")
  mod.open(POINT, GHOSTTY_APP)
  eq(count("rex hosts"), 2, "a new label is asked for at its first opening")
  eq(shown(rows()[5]), "scratch | - | ", "which shows it with no machine yet")
  table.insert(d.world.windows, rexWindow(407, "fish ~ - late"))
  mod.open(POINT, GHOSTTY_APP)
  answerRound()
  d.world.jsonDecodeMap["{theirs}"] = sessions("backend", "shared", "scratch", "late")

  mod.open(POINT, GHOSTTY_APP)
  eq(shown(rows()[5]), "scratch | - | vm-8cpu", "and the next with it")
  eq(shown(rows()[6]), "gone | - | ", "a label no server has")
  eq(count("rex hosts"), 3, "one first listed while a round ran is asked for after it")
  answerRound()
  mod.open(POINT, GHOSTTY_APP)
  eq(shown(rows()[7]), "late | - | vm-8cpu", "and found")
  eq(count("rex hosts"), 3, "while the label no server has is not asked for again")

  d.world.now = d.world.now + 600
  mod.open(POINT, GHOSTTY_APP)
  eq(count("rex hosts"), 4, "until the 10 minutes are up")
end)

test("a host that does not answer has no sessions and is not alerted; this Mac's server is", function()
  local mod = loadWithRex()
  local function round(mineCode, theirsCode)
    d.world.now = d.world.now + 600
    mod.open(POINT, GHOSTTY_APP)
    answerRound(mineCode, theirsCode)
    mod.open(POINT, GHOSTTY_APP)
  end

  round(0, 4)
  eq(#d.world.alerts, 0, "a host down is not alerted")
  eq(shown(rows()[1]), "dotfiles | mbp | ", "this Mac's sessions are known all the same")
  eq(shown(rows()[2]), "backend | - | ", "the host's are not")
  eq(shown(rows()[3]), "shared | mbp | ", "and a label it shares is this Mac's alone")

  round(0, 0)
  eq(shown(rows()[2]), "backend | - | vm-8cpu", "the host back, its sessions are")

  round(1, 0)
  eq(#d.world.alerts, 1, "this Mac's server not answering is alerted")
  eq(shown(rows()[2]), "backend | - | vm-8cpu", "and what the last whole round found stands")

  round(0, 0)
  eq(#d.world.alerts, 1, "the next round runs clean")
  eq(shown(rows()[3]), "shared | - | mbp / vm-8cpu", "and is taken")
end)

test("what a server writes that is not its list gives the round up, alerted", function()
  local mod = loadWithRex()
  mod.open(POINT, GHOSTTY_APP)
  running("machine_name.sh").finish(0, "mbp\n", "")
  running("rex hosts").finish(0, "<html>", "")
  eq(#d.world.alerts, 1, "hosts that are not JSON")

  mod.open(POINT, GHOSTTY_APP)
  running("rex hosts").finish(0, "{hosts}", "")
  local mine = running("rex ls")
  d.world.jsonDecodeMap["{theirs}"] = { sessions = { { session_id = "session:1" } } }
  running("rex -S vm-8cpu ls").finish(0, "{theirs}", "")
  eq(#d.world.alerts, 2, "a session with no label")
  eq(mine.running, false, "and the round's other commands are stopped")

  mod.open(POINT, GHOSTTY_APP)
  running("rex hosts").timeOut()
  eq(#d.world.alerts, 3, "a command past its timeout")
  mod.open(POINT, GHOSTTY_APP)
  eq(count("rex hosts"), 4, "and the sessions are asked for again at the opening after each")
end)

test("a Rex window listed while macOS knows no Rex app is alerted", function()
  local mod = loadWithRex()
  d.world.appPaths = {}
  eq(pcall(mod.open, POINT, GHOSTTY_APP), false, "raised")
  eq(mod.isOpen(), true, "once the HUD is shown")
  eq(#d.world.alerts, 1, "and alerted")
  eq(#d.world.tasks, 1, "and nothing run but the icons' helper")
end)

h.finish()
