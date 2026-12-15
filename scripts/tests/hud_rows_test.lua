-- Window-row formatting (ghostty.lua, chrome.lua, chrome_tabs.lua and
-- hud_rows.lua, wired into hud.lua): a Ghostty title's leading "(<machine>) "
-- stripped into a tag, or an Emblem where the machine has a color; a Chrome
-- title's profile suffix stripped into an Emblem
-- and its first named tab group promoted to the row title. A Rex window's
-- row is hud_rex_test.lua's.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, uiTheme, loadMod, test = h.eq, h.uiTheme, h.loadMod, h.test
local GHOSTTY_APP, CHROME_APP = d.GHOSTTY_APP, d.CHROME_APP

local BELL = "\240\159\148\148"

test("ghostty.parseWindowTitle strips bell, leading (<machine>) and tmux brackets, leaving others alone", function()
  local ghostty = require("ghostty")

  local title, machine, bell = ghostty.parseWindowTitle("(mbp) [eye-breaks]")
  eq(title, "eye-breaks", "tmux session body")
  eq(machine, "mbp", "tmux session machine")
  eq(bell, false, "no bell")

  title, machine, bell = ghostty.parseWindowTitle("(vm-8cpu) fish: ~/work")
  eq(title, "fish: ~/work", "fish idle body")
  eq(machine, "vm-8cpu", "hyphenated machine")
  eq(bell, false, "no bell on fish title")

  title, machine, bell = ghostty.parseWindowTitle("(box_1.dev) * agy: Review PR")
  eq(title, "* agy: Review PR", "agy body with status marker")
  eq(machine, "box_1.dev", "underscore and dot in machine")
  eq(bell, false, "no bell on agy title")

  title, machine, bell = ghostty.parseWindowTitle(BELL .. " (vm-8cpu) [bench]")
  eq(title, "bench", "bell stripped from tmux title")
  eq(machine, "vm-8cpu", "machine parsed after bell prefix")
  eq(bell, true, "bell reported")

  title, machine, bell = ghostty.parseWindowTitle("[vm/api]")
  eq(title, "vm/api", "bare tmux title stripped")
  eq(machine, nil, "no machine for bare tmux title")
  eq(bell, false, "no bell on bare tmux title")

  title, machine, bell = ghostty.parseWindowTitle(BELL .. " [bench]")
  eq(title, "bench", "bell stripped from bare tmux title")
  eq(machine, nil, "no machine for bare bell tmux title")
  eq(bell, true, "bell reported on bare tmux title")

  title, machine, bell = ghostty.parseWindowTitle(BELL .. " ~/.dotfiles")
  eq(title, "~/.dotfiles", "bell stripped from plain title")
  eq(machine, nil, "no machine on plain bell title")
  eq(bell, true, "bell reported on plain title")

  title, machine, bell = ghostty.parseWindowTitle(BELL .. " (mbp)")
  eq(title, "(mbp)", "bell stripped while bare machine stays body")
  eq(machine, nil, "no machine without body")
  eq(bell, true, "bell reported")

  for _, raw in ipairs({
    "~/.dotfiles",
    "(mbp)",
    "(mbp)   ",
    "() [main]",
    "(two words) [main]",
    "[]",
    "[   ]",
    "[a] [b]",
    BELL,
    BELL .. "   ",
    "",
  }) do
    local t, m, b = ghostty.parseWindowTitle(raw)
    eq(t, raw, "unchanged title for " .. string.format("%q", raw))
    eq(m, nil, "no machine for " .. string.format("%q", raw))
    eq(b, false, "no bell for " .. string.format("%q", raw))
  end
end)

test("Ghostty windows strip machine prefix into a tag and unwrap tmux brackets without tmux/current tags", function()
  local mod = loadMod({
    frontApp = GHOSTTY_APP,
    underPid = 10,
    windows = {
      {
        id = 101,
        title = "(mbp) [eye-breaks]",
        appBundleId = "com.mitchellh.ghostty",
        appName = "Ghostty",
        lastFocusOrder = 0,
      },
      {
        id = 102,
        title = BELL .. " (vm-8cpu) [backend]",
        appBundleId = "com.mitchellh.ghostty",
        appName = "Ghostty",
        lastFocusOrder = 1,
      },
      {
        id = 103,
        title = "~/.dotfiles",
        appBundleId = "com.mitchellh.ghostty",
        appName = "Ghostty",
        lastFocusOrder = 2,
      },
    },
  })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  for _, paneName in ipairs({ "ghostty_windows", "all_windows" }) do
    local rows = d.world.lastPayload.panes[paneName].rows
    eq(rows[1].title, "eye-breaks", paneName .. " strips local machine prefix and tmux brackets")
    eq(#rows[1].tags, 1, paneName .. " carries machine tag alone (no tmux or current tag)")
    eq(rows[1].tags[1].text, "mbp", paneName .. " local machine tag comes first")
    eq(rows[1].detail, "", paneName .. " current carries no detail text")
    eq(rows[1].app, "Ghostty", paneName .. " carries appName for Search")

    eq(rows[1].status, nil, paneName .. " quiet window has no status")

    eq(rows[2].title, "backend", paneName .. " strips bell, remote machine prefix and tmux brackets")
    eq(#rows[2].tags, 1, paneName .. " carries machine tag alone")
    eq(rows[2].tags[1].text, "vm-8cpu", paneName .. " remote machine tag text")
    eq(rows[2].status.symbol, "row-symbol:bell.fill", paneName .. " bell moves to trailing symbol")
    eq(rows[2].status.tone, "amber", paneName .. " bell symbol is amber")
    eq(rows[2].status.text, "bell", paneName .. " bell searchable text")

    eq(rows[3].title, "~/.dotfiles", paneName .. " leaves plain Ghostty title alone")
    eq(#rows[3].tags, 0, paneName .. " plain Ghostty window has no tag")
    eq(rows[3].status, nil, paneName .. " plain window has no status")
  end
end)

test("a Ghostty window of a machine given a color carries it as an Emblem, any other machine as a tag", function()
  local function ghosttyWindow(id, title)
    return { id = id, title = title, appBundleId = "com.mitchellh.ghostty", appName = "Ghostty", lastFocusOrder = id }
  end
  local mod = loadMod({
    frontApp = GHOSTTY_APP,
    underPid = 10,
    localConfig = { machine_colors = { ["mbp"] = "#34c759", ["vm-8cpu"] = "#5e5ce6" } },
    windows = {
      ghosttyWindow(101, "(mbp) [eye-breaks]"),
      ghosttyWindow(102, BELL .. " (vm-8cpu) [backend]"),
      ghosttyWindow(103, "(vm-gpu) fish: ~/work"),
      ghosttyWindow(104, "~/.dotfiles"),
    },
  })
  mod.open({ x = 800, y = 400 }, GHOSTTY_APP)
  for _, paneName in ipairs({ "ghostty_windows", "all_windows" }) do
    local rows = d.world.lastPayload.panes[paneName].rows
    local function shown(i)
      local e, tags = rows[i].emblem, {}
      for _, tag in ipairs(rows[i].tags) do
        table.insert(tags, tag.text)
      end
      return string.format(
        "%s | %s | %s",
        rows[i].title,
        e and (e.text .. " " .. e.color .. " " .. e.ink) or "-",
        table.concat(tags, ",")
      )
    end
    eq(shown(1), "eye-breaks | mbp #34c759 #000000 | ", paneName .. ": black on a light color, and no tag")
    eq(shown(2), "backend | vm-8cpu #5e5ce6 #ffffff | ", paneName .. ": white on a dark color, bell off the title")
    eq(shown(3), "fish: ~/work | - | vm-gpu", paneName .. ": a machine given no color keeps its tag")
    eq(shown(4), "~/.dotfiles | - | ", paneName .. ": a title naming no machine")
  end

  for _, bad in ipairs({ "#abc", "orange", 255 }) do
    local ok, err = pcall(loadMod, { localConfig = { machine_colors = { ["vm"] = bad } } })
    eq(ok, false, "a color written " .. tostring(bad) .. " stops the load")
    eq(
      tostring(err):find('machine_colors["vm"]', 1, true) ~= nil and tostring(err):find("#rrggbb", 1, true) ~= nil,
      true,
      "and the error names the entry and the form to write: " .. tostring(err)
    )
  end
end)

test("Chrome windows strip suffix and carry their profile as an Emblem in its Chrome color", function()
  local mod = loadMod({
    frontApp = CHROME_APP,
    underPid = 20,
    localConfig = { work_chrome_profile = "Profile 1", default_chrome_profile = "Default" },
    chromeLocalState = {
      profile = {
        info_cache = {
          ["Profile 1"] = { name = "alice@work.example", profile_color_seed = -16033840 },
          ["Default"] = { name = "alice@personal.example", profile_color_seed = -205879 },
        },
      },
    },
    windows = {
      {
        id = 201,
        title = "Meet - standup - Google Chrome - Alice (alice@work.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 0,
      },
      {
        id = 202,
        title = "Inbox - Gmail - Google Chrome - GuestName",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 1,
      },
      {
        id = 203,
        title = "Docs - Google Chrome - Alice (alice@personal.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 2,
      },
      {
        id = 204,
        title = "Meet - OKRs - Part of group gsuite - Camera and microphone recording"
          .. " - Google Chrome - Alice (alice@work.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 3,
      },
      {
        id = 205,
        title = "How tabs work - Part of group docs - Chrome Help - Part of group ops - Google Chrome",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 4,
      },
    },
  })
  mod.open({ x = 800, y = 400 }, CHROME_APP)
  eq(d.world.lastPayload.activePane, "chrome_windows", "multi-window Chrome defaults to chrome_windows")
  eq(d.world.lastPayload.colors.mark, uiTheme.palette("dark").mark, "Chrome uses dark palette")
  local rows = d.world.lastPayload.panes.chrome_windows.rows
  eq(rows[1].title, "Meet - standup", "tab title stripped of Chrome/profile suffix")
  eq(rows[1].detail, "", "current carries no detail text")
  eq(rows[2].title, "Inbox - Gmail", "other profile tab title stripped")
  eq(rows[3].title, "Docs", "personal tab title stripped")
  eq(rows[4].title, "gsuite", "Chrome pane replaces window title with the tab group")
  eq(rows[4].status.symbol, "row-symbol:video.fill", "grouped Meet call keeps its recording symbol")
  eq(rows[4].status.tone, "red", "recording symbol is red")
  eq(rows[5].title, "ops", "Chrome pane promotes Chrome's own marker to the title")
  eq(rows[5].status, nil, "quiet Chrome window carries no status")

  local allRows = d.world.lastPayload.panes.all_windows.rows
  eq(allRows[1].detail, "", "All windows drops app name and carries no current detail")
  eq(allRows[4].title, "gsuite", "All windows replaces window title with the tab group")
  eq(allRows[5].title, "ops", "All windows promotes Chrome's own marker to the title")

  for paneName, list in pairs({ chrome_windows = rows, all_windows = allRows }) do
    local function emblem(i)
      local e = list[i].emblem
      return e and string.format("%s %s %s", e.text, e.color, e.ink)
    end
    eq(emblem(1), "work #0b57d0 #ffffff", paneName .. ": the work profile, white on its dark color")
    eq(emblem(2), "GuestName #636366 #ffffff", paneName .. ": a profile Chrome does not record, gray under its name")
    eq(emblem(3), "personal #fcdbc9 #000000", paneName .. ": the default profile, black on its pale color")
    eq(emblem(4), "work #0b57d0 #ffffff", paneName .. ": a window titled by its tab group")
    eq(emblem(5), nil, paneName .. ": a title naming no profile")
    for i = 1, 5 do
      eq(#list[i].tags, 0, paneName .. ": the profile is no tag, row " .. i)
    end
  end
end)

test("Chrome rows prefer the window's first tab group from chrome_tabs over the active tab's group", function()
  local mod = loadMod({
    frontApp = CHROME_APP,
    underPid = 20,
    localConfig = { work_chrome_profile = "Profile 1", default_chrome_profile = "Default" },
    chromeLocalState = {
      profile = {
        info_cache = {
          ["Profile 1"] = { name = "alice@work.example" },
          ["Default"] = { name = "alice@personal.example" },
        },
      },
    },
    windows = {
      {
        id = 211,
        title = "New Tab - Google Chrome - Alice (alice@work.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 0,
      },
      {
        id = 212,
        title = "Meet - OKRs - Part of group docs - Google Chrome - Alice (alice@work.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 1,
      },
      {
        id = 213,
        title = "Dashboard - Google Chrome - Alice (alice@work.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 2,
      },
      {
        id = 214,
        title = "Calendar - Part of group home - Google Chrome - Alice (alice@personal.example)",
        appBundleId = "com.google.Chrome",
        appName = "Google Chrome",
        lastFocusOrder = 3,
      },
    },
  })
  local chromeTabs = require("chrome_tabs")
  assert(chromeTabs.updateSnapshot(d.snapshot("work-profile-uuid", {
    d.snapshotWindow({ id = 1, focused = true, activeTabTitle = "New Tab", groups = { "gsuite" } }),
    d.snapshotWindow({ id = 2, activeTabTitle = "Meet - OKRs", activeTabGroup = "docs", groups = { "gsuite" } }),
    d.snapshotWindow({ id = 3, activeTabTitle = "Dashboard" }),
  })))

  mod.open({ x = 800, y = 400 }, CHROME_APP)
  for _, paneName in ipairs({ "chrome_windows", "all_windows" }) do
    local rows = d.world.lastPayload.panes[paneName].rows

    eq(rows[1].title, "gsuite", paneName .. " uses first tab group as title for ungrouped active tab")
    eq(rows[1].emblem.text, "work", paneName .. " work profile Emblem")

    eq(rows[2].title, "gsuite", paneName .. " uses first tab group as title even when active tab is in another group")
    eq(rows[2].emblem.text, "work", paneName .. " keeps profile Emblem")

    eq(rows[3].title, "Dashboard", paneName .. " keeps active tab title when window has no tab group")
    eq(rows[3].emblem.text, "work", paneName .. " work profile Emblem")

    eq(rows[4].title, "home", paneName .. " promotes active tab's group to title when profile is unreported")
    eq(rows[4].emblem.text, "personal", paneName .. " personal profile Emblem")
  end
end)

test("Chrome rows surface recording and audio states as trailing status symbols", function()
  local function chromeWin(id, title)
    return { id = id, title = title, appBundleId = "com.google.Chrome", appName = "Google Chrome", lastFocusOrder = id }
  end
  local mod = loadMod({
    frontApp = CHROME_APP,
    underPid = 20,
    windows = {
      chromeWin(301, "Meet - OKRs - Part of group gsuite - Camera and microphone recording - Google Chrome - Work"),
      chromeWin(302, "Photo - Camera recording - Google Chrome - Work"),
      chromeWin(303, "Huddle - Microphone recording - Google Chrome - Work"),
      chromeWin(304, "Lo-fi - Audio playing - Google Chrome - Personal"),
      chromeWin(305, "Spotify - Audio playing - Pinned - Google Chrome - Personal"),
      chromeWin(306, "YouTube - Audio muted - Google Chrome - Personal"),
      chromeWin(307, "Roadmap - Google Chrome - Work"),
    },
  })
  local chromeTabs = require("chrome_tabs")
  assert(chromeTabs.updateSnapshot(d.snapshot("work-profile", {
    d.snapshotWindow({
      id = 1,
      activeTabTitle = "Meet - OKRs",
      activeTabAudible = true,
      anyTabAudible = true,
      activeTabGroup = "gsuite",
      groups = { "gsuite" },
    }),
    d.snapshotWindow({ id = 2, activeTabTitle = "Roadmap", anyTabAudible = true, groups = { "docs" } }),
  })))

  mod.open({ x = 800, y = 400 }, CHROME_APP)
  local payload = d.world.lastPayload
  for _, name in ipairs({ "bell.fill", "speaker.wave.2.fill", "video.fill", "mic.fill" }) do
    eq(
      payload.icons["row-symbol:" .. name],
      string.format("data:image/png;base64,symbol:%s:%s:%s", name, uiTheme.hud.statusSymbolPt, h.SIZES["row-status"]),
      "row status symbol drawn: " .. name
    )
  end

  local function stateOf(row)
    local s = row.status
    return string.format("%s | %s", row.title, s and (s.symbol .. " " .. (s.tone or "-") .. " " .. s.text) or "-")
  end
  local rows = payload.panes.chrome_windows.rows
  eq(stateOf(rows[1]), "gsuite | row-symbol:video.fill red recording", "camera+mic recording wins over audio")
  eq(stateOf(rows[2]), "Photo | row-symbol:video.fill red recording", "camera recording stripped to video symbol")
  eq(stateOf(rows[3]), "Huddle | row-symbol:mic.fill red recording", "mic recording stripped to mic symbol")
  eq(stateOf(rows[4]), "Lo-fi | row-symbol:speaker.wave.2.fill - audio", "active audio stripped to speaker symbol")
  eq(stateOf(rows[5]), "Spotify - Pinned | row-symbol:speaker.wave.2.fill - audio", "pinned audio stripped cleanly")
  eq(stateOf(rows[6]), "YouTube - Audio muted | -", "muted tab shows no audio symbol")
  eq(stateOf(rows[7]), "docs | row-symbol:speaker.wave.2.fill - audio", "background tab audio shown on grouped window")

  mod.open({ x = 800, y = 400 }, CHROME_APP)
  eq(d.world.lastPayload.icons, nil, "row status symbols are sent once")
end)

test("an opening matches the Chrome windows to their tab groups once, for all its panes", function()
  local mod = loadMod({ frontApp = CHROME_APP, underPid = 20 })
  local chromeTabs = require("chrome_tabs")
  local describe, calls = chromeTabs.describe, 0
  chromeTabs.describe = function(windows)
    calls = calls + 1
    return describe(windows)
  end
  mod.open({ x = 800, y = 400 }, CHROME_APP)
  eq(calls, 1, "one match for the Ghostty, Chrome, Slack and All Windows panes")
end)

test("Slack windows strip trailing ' - Slack' while leaving bare 'Slack' alone", function()
  local mod = loadMod({
    frontApp = d.SLACK_APP,
    underPid = 30,
    windows = {
      {
        id = 301,
        title = "Activity - Acme Org - Slack",
        appBundleId = "com.tinyspeck.slackmacgap",
        appName = "Slack",
        lastFocusOrder = 0,
      },
      {
        id = 302,
        title = "Slack",
        appBundleId = "com.tinyspeck.slackmacgap",
        appName = "Slack",
        lastFocusOrder = 1,
      },
    },
  })
  mod.open({ x = 800, y = 400 }, d.SLACK_APP)
  local rows = d.world.lastPayload.panes.all_windows.rows
  eq(rows[1].title, "Activity - Acme Org", "trailing ' - Slack' stripped")
  eq(rows[2].title, "Slack", "bare 'Slack' left alone")
end)

h.finish()
