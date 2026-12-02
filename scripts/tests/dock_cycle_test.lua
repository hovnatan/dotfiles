-- dock_cycle.lua, through the real windowd.lua, against Hammerspoon doubles:
--
--   test --hover()--> doubled Dock observer --> update --> doubled tap
--   test --click()--> doubled tap --> onLeftMouse --> doubled timer
--                                                        |
--                               doubled windowd <-- windowd.focus
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local d = require("dock_cycle_doubles")
local MOUSE_DOWN, MOUSE_UP, UP, world, icon, CHROME_PATH, CHROME_ICON, CHROME_ICON_HIDDEN, SLACK_ICON, ON_CHROME, ON_SLACK, IN_WINDOW, app, window, load, hover, onChrome, mouse, click, clickLeftAlone, focused, after102, loggedLine, test, note =
  d.MOUSE_DOWN,
  d.MOUSE_UP,
  d.UP,
  d.world,
  d.icon,
  d.CHROME_PATH,
  d.CHROME_ICON,
  d.CHROME_ICON_HIDDEN,
  d.SLACK_ICON,
  d.ON_CHROME,
  d.ON_SLACK,
  d.IN_WINDOW,
  d.app,
  d.window,
  d.load,
  d.hover,
  d.onChrome,
  d.mouse,
  d.click,
  d.clickLeftAlone,
  d.focused,
  d.after102,
  d.loggedLine,
  d.test,
  d.note

test("the tap runs only while the pointer is on the front app's icon", function()
  load()
  assert(world.observers[1].running and world.observers[1].pid == 77, "the Dock is not watched")
  assert(not world.tap.running, "the tap runs with the pointer in a window")
  hover(SLACK_ICON, ON_SLACK)
  assert(not world.tap.running, "the tap runs on another app's icon")
  hover(CHROME_ICON, ON_CHROME)
  assert(world.tap.running, "the tap did not start on the front app's icon")
  hover(SLACK_ICON, ON_SLACK)
  assert(not world.tap.running, "the tap did not stop on the next icon")
end)

-- The Dock names the icon again as the pointer leaves it, e.g. pointer
-- (867, 981) over the frame from y 994 (2026-11-18).
test("the pointer leaving the Dock stops the tap, though the Dock names the icon still", function()
  onChrome()
  hover(CHROME_ICON, { x = 867, y = 981 })
  assert(not world.tap.running, "the tap still runs")
end)

-- The notification comes as the pointer crosses the icon's side, e.g.
-- pointer x 1010 for the frame from x 1010, read a point short of it.
test("the pointer read a point short of the icon's side arms the tap", function()
  load()
  hover(CHROME_ICON, { x = 847.4, y = 1040 })
  assert(world.tap.running, "the tap did not start")
end)

-- Pointer at the screen's bottom edge (867, 1080), the icon's frame not up
-- yet at y 1085, and no second notification once it is (2026-11-18).
test("an icon named while the Dock slides in arms the tap", function()
  load()
  hover(CHROME_ICON_HIDDEN, { x = 867, y = 1080 })
  assert(world.tap.running, "the tap did not start")
end)

test("a folder or the Trash under the pointer is not an app's icon", function()
  load()
  hover(icon(CHROME_PATH, 848, UP, "AXFolderDockItem"), ON_CHROME)
  assert(not world.tap.running, "the tap runs on a folder")
  hover(icon(nil, 848, UP, "AXTrashDockItem"), ON_CHROME)
  assert(not world.tap.running, "the tap runs on the Trash")
end)

test("another app coming to front under the pointer stops the tap", function()
  onChrome()
  world.front = app("com.tinyspeck.slackmacgap", "/Applications/Slack.app")
  world.onApp("Slack", "activated")
  assert(not world.tap.running, "the tap still runs for the app left")
end)

test("a Dock on a side of the screen is said, not guessed at", function()
  onChrome({ orientation = "AXVerticalOrientation" })
  assert(not world.tap.running, "the tap runs")
  assert(#world.alerts == 1, "alerted " .. #world.alerts .. " times")
  assert(world.alerts[1]:find("only one at the bottom is handled", 1, true), world.alerts[1])
end)

test("clicks walk the windows, the most recently used first, and go round", function()
  onChrome({ windows = { window(103, 4), window(101, 0), window(104, 6), window(102, 1) } })
  for _ = 1, 5 do
    local down, up = click()
    assert(down == true and up == true, "a click reached the Dock")
  end
  assert(focused() == "102 103 104 101 102", focused())
end)

-- Each window landed on becomes windowd's most recent, so asking at every
-- click would flip between the first two.
test("the order is the one at the walk's first click", function()
  onChrome()
  click()
  world.windows = after102()
  click()
  assert(focused() == "102 103", focused())
end)

test("a walk left alone starts over from the order then", function()
  onChrome()
  click()
  world.windows = after102()
  world.now = world.now + 6
  click()
  assert(focused() == "102 101", focused())
end)

test("the pointer leaving the icon ends the walk", function()
  onChrome()
  click()
  world.windows = after102()
  hover(CHROME_ICON, IN_WINDOW)
  hover(CHROME_ICON, ON_CHROME)
  click()
  assert(focused() == "102 101", focused())
end)

-- A click then is for the window under the pointer; the walk goes on once
-- the Dock is back.
test("the Dock hiding under a pointer that stays put does not end the walk", function()
  onChrome()
  click()
  hover(CHROME_ICON_HIDDEN, ON_CHROME)
  clickLeftAlone("a click with the Dock hidden")
  assert(not world.tap.running, "the tap still runs")
  hover(CHROME_ICON, ON_CHROME)
  click()
  assert(focused() == "102 103", focused())
end)

-- The Dock tells nothing of a pointer that leaves while it is hidden, or
-- past the end of its row.
test("a click off the icon is left alone, and stops the tap", function()
  for what, pointer in pairs({ ["in a window"] = IN_WINDOW, ["beside the icon"] = { x = 700, y = 1040 } }) do
    onChrome()
    world.pointer = pointer
    clickLeftAlone("a click " .. what)
    assert(not world.tap.running, "the tap still runs after a click " .. what)
    assert(focused() == "", "a window came forward")

    -- Where the pointer and the icon were, to tell a click that left the
    -- Dock from one misjudged.
    local line =
      string.format("disarmed: click off the icon: pointer (%d, %d), icon (848, 994) 65 x 81", pointer.x, pointer.y)
    assert(loggedLine(line), "not logged: " .. line)
  end
end)

test("a click on an icon whose app has quit says the icon is gone", function()
  local quit = icon(CHROME_PATH, 848)
  load()
  hover(quit, ON_CHROME)
  quit.AXFrame = nil
  clickLeftAlone("a click on a gone icon")
  assert(loggedLine("disarmed: click off the icon: pointer (880, 1040), icon gone"), "not logged")
end)

test("a click below the icon, down to the screen's edge, is on it", function()
  onChrome()
  world.pointer = { x = 880, y = 1079.5 }
  local down = click()
  assert(down == true, "the click reached the Dock")
end)

test("a click with a modifier held is the Dock's", function()
  onChrome()
  clickLeftAlone("a modified click", { ctrl = true })
  assert(#world.commands == 0, "windowd was asked")
end)

test("an app with one window keeps the Dock's own click", function()
  onChrome({ windows = { window(101, 0), window(201, 1, { appBundleId = "com.tinyspeck.slackmacgap" }) } })
  clickLeftAlone("the click")
  assert(focused() == "", "a window came forward")
  assert(#world.alerts == 0, "alerted: " .. tostring(world.alerts[1]))
end)

test("a minimized window is not walked to", function()
  onChrome({ windows = { window(101, 0), window(102, 1, { isMinimized = true }), window(103, 2) } })
  click()
  click()
  assert(focused() == "103 101", focused())
end)

test("what windowd says goes in the alert, and the click is the Dock's", function()
  onChrome({ listError = "windowd has no Accessibility permission" })
  clickLeftAlone("a click with no list")
  assert(#world.alerts == 1, "alerted " .. #world.alerts .. " times")
  assert(
    world.alerts[1]:find("dock_cycle: listing windows failed: windowd has no Accessibility permission", 1, true),
    world.alerts[1]
  )
end)

test("a click made while a window is coming forward, which then fails, is swallowed whole", function()
  onChrome()
  world.focusError = "window 102 has closed"
  local nestedDown
  world.duringFocus = function()
    nestedDown = world.tap.fn(mouse(MOUSE_DOWN))
  end
  click()
  assert(nestedDown == true, "the down that came during the focus was not swallowed")
  local up = world.tap.fn(mouse(MOUSE_UP))
  assert(up == true, "the up of a swallowed down reached the Dock")
  assert(#world.alerts == 1, "alerted " .. #world.alerts .. " times: " .. tostring(world.alerts[2]))
  assert(world.alerts[1]:find("bringing window 102 forward failed", 1, true), world.alerts[1])
  world.focusError = nil
  click()
  assert(focused() == "102 102", "the click after starts a walk over: " .. focused())
end)

test("with no window current the first click goes to the app's most recent window", function()
  onChrome({ noCurrent = true })
  click()
  click()
  assert(focused() == "101 102", focused())
end)

test("a window that cannot come forward is alerted, and the next click starts over", function()
  onChrome()
  world.focusError = "window 102 has closed"
  click()
  assert(#world.alerts == 1, "alerted " .. #world.alerts .. " times")
  assert(world.alerts[1]:find("bringing window 102 forward failed", 1, true), world.alerts[1])
  world.focusError = nil
  world.windows = { window(101, 0), window(103, 4), window(104, 6) }
  click()
  assert(focused() == "102 103", focused())
end)

test("a restarted Dock is watched from the next app switch", function()
  load()
  world.dockPid = nil
  world.onApp("Chrome", "activated")
  assert(#world.observers == 1 and #world.alerts == 0, "the moment with no Dock was not waited out")
  world.dockPid = 78
  world.onApp("Chrome", "activated")
  assert(#world.observers == 2, "the new Dock is not watched")
  assert(not world.observers[1].running, "the old Dock's observer still runs")
  assert(world.observers[2].pid == 78, "watching pid " .. world.observers[2].pid)
  hover(CHROME_ICON, ON_CHROME)
  assert(world.tap.running, "the new Dock's hover did not arm the tap")
end)

test("a Dock with no list of icons is said at load", function()
  local ok, err = pcall(load, { noList = true })
  assert(not ok, "it loaded")
  assert(tostring(err):find("shows no list of icons", 1, true), tostring(err))
  assert(#world.alerts == 1, "alerted " .. #world.alerts .. " times")
end)

test("no Dock at load is said", function()
  local ok, err = pcall(load, { dockPid = false })
  assert(not ok, "it loaded")
  assert(tostring(err):find("the Dock is not running", 1, true), tostring(err))
end)

test("arming and clicks are logged", function()
  onChrome()
  click()
  hover(CHROME_ICON, IN_WINDOW)
  for _, text in ipairs({
    "watching the Dock (pid 77)",
    "armed: pointer on com.google.Chrome's icon",
    "walk: 4 windows of com.google.Chrome",
    "click: window 2 of 4, id 102",
    "disarmed: pointer off the icon",
    "walk over: pointer left the icon",
  }) do
    assert(loggedLine(text), "not logged: " .. text)
  end
end)

test("missing AXURL or AXFrame on a Dock icon disarms cleanly without crashing", function()
  load()
  hover(icon(nil, 848, UP, "AXApplicationDockItem"), ON_CHROME)
  assert(not world.tap.running, "armed without AXURL")
  local noFrame = icon(CHROME_PATH, 848)
  noFrame.AXFrame = nil
  hover(noFrame, ON_CHROME)
  assert(not world.tap.running, "armed without AXFrame")
  assert(#world.alerts == 0, "unexpected alert: " .. tostring(world.alerts[1]))
end)

test("app switches away from the Dock skip Dock AXSelectedChildren IPC", function()
  load()
  world.axSelectedReads = 0
  world.pointer = IN_WINDOW
  world.onApp("Slack", "activated", app("com.tinyspeck.slackmacgap", "/Applications/Slack.app"))
  assert(world.axSelectedReads == 0, "read AXSelectedChildren " .. world.axSelectedReads .. " time(s)")
end)

os.exit(d.finish() == 0 and 0 or 1)
