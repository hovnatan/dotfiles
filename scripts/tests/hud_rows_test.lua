-- Window-row formatting (ghostty.lua, chrome.lua, chrome_tabs.lua and
-- hud_rows.lua, wired into hud.lua): a Ghostty title's leading "(<machine>) "
-- stripped into a tag; a Chrome title's profile suffix stripped into a tag (the
-- work and personal profiles' alone with a tone) and its first named tab group
-- promoted to the row title.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, uiTheme, loadMod, test = h.eq, h.uiTheme, h.loadMod, h.test
local GHOSTTY_APP, CHROME_APP = d.GHOSTTY_APP, d.CHROME_APP

local BELL = "\240\159\148\148"

test("ghostty.parseWindowTitle strips leading (<machine>) and tmux brackets, leaving others alone", function()
  local ghostty = require("ghostty")

  local title, machine, isTmux = ghostty.parseWindowTitle("(mbp) [eye-breaks]")
  eq(title, "eye-breaks", "tmux session body")
  eq(machine, "mbp", "tmux session machine")
  eq(isTmux, true, "tmux session detected")

  title, machine, isTmux = ghostty.parseWindowTitle("(vm-8cpu) fish: ~/work")
  eq(title, "fish: ~/work", "fish idle body")
  eq(machine, "vm-8cpu", "hyphenated machine")
  eq(isTmux, false, "non-tmux shell")

  title, machine, isTmux = ghostty.parseWindowTitle("(box_1.dev) * agy: Review PR")
  eq(title, "* agy: Review PR", "agy body with status marker")
  eq(machine, "box_1.dev", "underscore and dot in machine")
  eq(isTmux, false, "non-tmux agy title")

  title, machine, isTmux = ghostty.parseWindowTitle(BELL .. " (vm-8cpu) [bench]")
  eq(title, BELL .. " bench", "bell prefix preserved on stripped tmux title")
  eq(machine, "vm-8cpu", "machine parsed after bell prefix")
  eq(isTmux, true, "tmux session detected after bell")

  title, machine, isTmux = ghostty.parseWindowTitle("[vm/api]")
  eq(title, "vm/api", "bare tmux title stripped")
  eq(machine, nil, "no machine for bare tmux title")
  eq(isTmux, true, "bare tmux session detected")

  title, machine, isTmux = ghostty.parseWindowTitle(BELL .. " [bench]")
  eq(title, BELL .. " bench", "bell preserved on bare tmux title")
  eq(machine, nil, "no machine for bare bell tmux title")
  eq(isTmux, true, "bare bell tmux session detected")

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
    local t, m, tx = ghostty.parseWindowTitle(raw)
    eq(t, raw, "unchanged title for " .. string.format("%q", raw))
    eq(m, nil, "no machine for " .. string.format("%q", raw))
    eq(tx, false, "not tmux for " .. string.format("%q", raw))
  end
end)

test("Ghostty windows strip machine prefix and tmux brackets into tags in Ghostty and All panes", function()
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
    eq(#rows[1].tags, 3, paneName .. " carries machine, tmux, and current tags")
    eq(rows[1].tags[1].text, "mbp", paneName .. " local machine tag comes first")
    eq(rows[1].tags[1].tone, nil, paneName .. " local machine tag is neutral")
    eq(rows[1].tags[2].text, "tmux", paneName .. " tmux tag follows machine")
    eq(rows[1].tags[2].tone, nil, paneName .. " tmux tag is neutral")
    eq(rows[1].tags[3].text, "current", paneName .. " current tag goes at the back")
    eq(rows[1].tags[3].tone, nil, paneName .. " current tag is neutral")
    eq(rows[1].current, true, paneName .. " marks current row")
    eq(rows[1].detail, "", paneName .. " current is a tag, not detail text")
    eq(rows[1].app, "Ghostty", paneName .. " carries appName for Search")

    eq(rows[2].title, BELL .. " backend", paneName .. " strips remote machine prefix and tmux brackets, keeps bell")
    eq(rows[2].tags[1].text, "vm-8cpu", paneName .. " remote machine tag text")
    eq(rows[2].tags[1].tone, nil, paneName .. " remote machine tag is neutral")
    eq(rows[2].tags[2].text, "tmux", paneName .. " tmux tag goes at the back")

    eq(rows[3].title, "~/.dotfiles", paneName .. " leaves plain Ghostty title alone")
    eq(#rows[3].tags, 0, paneName .. " plain Ghostty window has no tag")
  end
end)

test("Chrome windows strip suffix and show prominent profile tags", function()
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
  eq(rows[1].tags[1].text, "work", "work profile mapped to work")
  eq(rows[1].tags[1].tone, "amber", "work profile amber tag")
  eq(rows[1].tags[2].text, "current", "current window carries current tag")
  eq(rows[1].tags[2].tone, nil, "current tag is neutral")
  eq(rows[1].current, true, "current window marked current")
  eq(rows[1].detail, "", "current is a tag, not detail text")
  eq(#rows[1].tags, 2, "a current tab in no group carries profile and current tags")
  eq(rows[2].title, "Inbox - Gmail", "other profile tab title stripped")
  eq(rows[2].tags[1].text, "GuestName", "other profile keeps name")
  eq(rows[2].tags[1].tone, nil, "other profile uses neutral tag")
  eq(#rows[2].tags, 1, "a non-current tab in no group carries the profile tag alone")
  eq(rows[3].title, "Docs", "personal tab title stripped")
  eq(rows[3].tags[1].text, "personal", "default profile mapped to personal")
  eq(rows[3].tags[1].tone, "teal", "personal profile teal tag")
  eq(rows[4].title, "gsuite", "Chrome pane replaces window title with the tab group")
  eq(#rows[4].tags, 1, "Chrome pane drops the tab group tag once promoted to title")
  eq(rows[4].tags[1].text, "work", "profile tag stays")
  eq(rows[4].tags[1].tone, "amber", "the profile tag keeps its tone")
  eq(rows[5].title, "ops", "Chrome pane promotes Chrome's own marker to the title")
  eq(#rows[5].tags, 0, "one profile and group promoted to title leaves no tags")

  local allRows = d.world.lastPayload.panes.all_windows.rows
  eq(allRows[1].detail, "", "All windows drops app name and puts current in tags")
  eq(allRows[1].current, true, "All windows marks current row")
  eq(allRows[1].tags[1].text, "work", "All windows carries work profile tag")
  eq(allRows[1].tags[1].tone, "amber", "All windows work tag is amber")
  eq(allRows[1].tags[2].text, "current", "All windows carries current tag")
  eq(allRows[1].tags[2].tone, nil, "All windows current tag is neutral")
  eq(allRows[2].detail, "", "All windows has no app-name footer on other rows")
  eq(allRows[2].tags[1].text, "GuestName", "All windows carries other profile tag")
  eq(allRows[2].tags[1].tone, nil, "All windows other profile tag is neutral")
  eq(allRows[3].detail, "", "All windows has no app-name footer on personal row")
  eq(allRows[3].tags[1].text, "personal", "All windows carries personal profile tag")
  eq(allRows[3].tags[1].tone, "teal", "All windows personal tag is teal")
  eq(allRows[4].title, "gsuite", "All windows replaces window title with the tab group")
  eq(#allRows[4].tags, 1, "All windows drops the tab group tag once promoted to title")
  eq(allRows[4].tags[1].text, "work", "All windows keeps profile tag")
  eq(allRows[4].tags[1].tone, "amber", "All windows profile tag keeps its tone")
  eq(allRows[5].title, "ops", "All windows promotes Chrome's own marker to the title")
  eq(#allRows[5].tags, 0, "one profile and group promoted to title leaves no tags")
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
    eq(#rows[1].tags, 2, paneName .. " carries profile and current tags only")
    eq(rows[1].tags[1].text, "work", paneName .. " profile tag comes first")
    eq(rows[1].tags[2].text, "current", paneName .. " current tag goes at the back")

    eq(rows[2].title, "gsuite", paneName .. " uses first tab group as title even when active tab is in another group")
    eq(#rows[2].tags, 1, paneName .. " drops group tag")
    eq(rows[2].tags[1].text, "work", paneName .. " keeps profile tag")

    eq(rows[3].title, "Dashboard", paneName .. " keeps active tab title when window has no tab group")
    eq(#rows[3].tags, 1, paneName .. " carries profile tag only")
    eq(rows[3].tags[1].text, "work", paneName .. " work profile tag")

    eq(rows[4].title, "home", paneName .. " promotes active tab's group to title when profile is unreported")
    eq(#rows[4].tags, 1, paneName .. " drops group tag")
    eq(rows[4].tags[1].text, "personal", paneName .. " personal profile tag")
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

test("every tone a tag carries has a .row-tag rule in hud.css", function()
  local css = assert(io.open(arg[1] .. "/home/.hammerspoon/hud.css")):read("a")
  for _, tone in ipairs({ "amber", "teal" }) do
    assert(css:find(".row-tag." .. tone .. " {", 1, true), "hud.css lacks .row-tag." .. tone)
  end
end)

h.finish()
