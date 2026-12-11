-- Window-row formatting (ghostty.lua, chrome.lua, chrome_tabs.lua and
-- hud_rows.lua, wired into hud.lua): a Ghostty title's leading "(<machine>) "
-- stripped into a tag, or an Emblem where the machine has a color; a Chrome
-- title's profile suffix stripped into an Emblem
-- and its first named tab group promoted to the row title.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, uiTheme, loadMod, test = h.eq, h.uiTheme, h.loadMod, h.test
local GHOSTTY_APP, CHROME_APP = d.GHOSTTY_APP, d.CHROME_APP

local BELL = "\240\159\148\148"

test("ghostty.parseWindowTitle strips leading (<machine>) and tmux brackets, leaving others alone", function()
  local ghostty = require("ghostty")

  local title, machine = ghostty.parseWindowTitle("(mbp) [eye-breaks]")
  eq(title, "eye-breaks", "tmux session body")
  eq(machine, "mbp", "tmux session machine")

  title, machine = ghostty.parseWindowTitle("(vm-8cpu) fish: ~/work")
  eq(title, "fish: ~/work", "fish idle body")
  eq(machine, "vm-8cpu", "hyphenated machine")

  title, machine = ghostty.parseWindowTitle("(box_1.dev) * agy: Review PR")
  eq(title, "* agy: Review PR", "agy body with status marker")
  eq(machine, "box_1.dev", "underscore and dot in machine")

  title, machine = ghostty.parseWindowTitle(BELL .. " (vm-8cpu) [bench]")
  eq(title, BELL .. " bench", "bell prefix preserved on stripped tmux title")
  eq(machine, "vm-8cpu", "machine parsed after bell prefix")

  title, machine = ghostty.parseWindowTitle("[vm/api]")
  eq(title, "vm/api", "bare tmux title stripped")
  eq(machine, nil, "no machine for bare tmux title")

  title, machine = ghostty.parseWindowTitle(BELL .. " [bench]")
  eq(title, BELL .. " bench", "bell preserved on bare tmux title")
  eq(machine, nil, "no machine for bare bell tmux title")

  for _, raw in ipairs({
    "~/.dotfiles",
    "(mbp)",
    "(mbp)   ",
    "() [main]",
    "(two words) [main]",
    "[]",
    "[   ]",
    "[a] [b]",
    BELL .. " ~/.dotfiles",
    BELL .. " (mbp)",
    "",
  }) do
    local t, m = ghostty.parseWindowTitle(raw)
    eq(t, raw, "unchanged title for " .. string.format("%q", raw))
    eq(m, nil, "no machine for " .. string.format("%q", raw))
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

    eq(rows[2].title, BELL .. " backend", paneName .. " strips remote machine prefix and tmux brackets, keeps bell")
    eq(#rows[2].tags, 1, paneName .. " carries machine tag alone")
    eq(rows[2].tags[1].text, "vm-8cpu", paneName .. " remote machine tag text")

    eq(rows[3].title, "~/.dotfiles", paneName .. " leaves plain Ghostty title alone")
    eq(#rows[3].tags, 0, paneName .. " plain Ghostty window has no tag")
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
    eq(shown(2), BELL .. " backend | vm-8cpu #5e5ce6 #ffffff | ", paneName .. ": white on a dark color")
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
  eq(rows[5].title, "ops", "Chrome pane promotes Chrome's own marker to the title")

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
  assert(chromeTabs.updateSnapshot({
    version = 1,
    profileKey = "work-profile-uuid",
    sentAt = 1000000,
    windows = {
      {
        id = 1,
        incognito = false,
        minimized = false,
        fullscreen = false,
        focused = true,
        activeTabTitle = "New Tab",
        activeTabAudible = false,
        firstGroup = "gsuite",
      },
      {
        id = 2,
        incognito = false,
        minimized = false,
        fullscreen = false,
        focused = false,
        activeTabTitle = "Meet - OKRs",
        activeTabAudible = false,
        activeTabGroup = "docs",
        firstGroup = "gsuite",
      },
      {
        id = 3,
        incognito = false,
        minimized = false,
        fullscreen = false,
        focused = false,
        activeTabTitle = "Dashboard",
        activeTabAudible = false,
      },
    },
  }))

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
