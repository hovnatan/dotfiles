-- hud.lua's panel (through real panel.lua) against Hammerspoon doubles: how
-- its page reaches the webview, and the glass backdrop under it.
-- Runs under plain Lua in CI on Linux and macOS.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("hud_harness")
local d = require("hud_doubles")
local eq, SIZES, loadMod, say, test = h.eq, h.SIZES, h.loadMod, h.say, h.test

test("the page reaches the webview with hud.css and hud.js put in place of their tags", function()
  loadMod()
  local page = d.world.html
  local css = assert(io.open(arg[1] .. "/home/.hammerspoon/hud.css")):read("a")
  local js = assert(io.open(arg[1] .. "/home/.hammerspoon/hud.js")):read("a")
  eq(page:find('<link rel="stylesheet"', 1, true), nil, "no stylesheet link left")
  assert(page:find("<style>\n" .. css .. "</style>", 1, true), "hud.css is in the page whole, as a <style>")
  eq(page:find("<script src=", 1, true), nil, "no script src left")
  assert(page:find("<script>\n" .. js .. "</script>", 1, true), "hud.js is in the page whole, as a <script>")
end)

test("a stylesheet link or script src written any other way raises, naming it", function()
  local dir = os.tmpname()
  os.remove(dir)
  assert(os.execute("mkdir " .. dir))
  local src = arg[1] .. "/home/.hammerspoon/"
  local html = assert(io.open(src .. "hud.html")):read("a")
  local other, n = html:gsub('<link rel="stylesheet" href="hud.css" />', '<link href="hud.css" rel="stylesheet">')
  eq(n, 1, "hud.html links hud.css once, as panel.lua expects")
  assert(io.open(dir .. "/hud.html", "w")):write(other):close()
  assert(os.execute("cp " .. src .. "hud.css " .. src .. "hud.js " .. dir))
  local ok, err = pcall(loadMod, { configdir = dir })
  eq(ok, false, "the page loads no stylesheet, so the load raises")
  assert(
    tostring(err):find('<link href="hud.css" rel="stylesheet">', 1, true),
    "the error names the link: " .. tostring(err)
  )

  local otherScript, sn = html:gsub('<script src="hud.js"></script>', '<script defer src="hud.js"></script>')
  eq(sn, 1, "hud.html loads hud.js once, as panel.lua expects")
  assert(io.open(dir .. "/hud.html", "w")):write(otherScript):close()
  ok, err = pcall(loadMod, { configdir = dir })
  os.execute("rm -r " .. dir)
  eq(ok, false, "the page loads no script, so the load raises")
  assert(tostring(err):find('<script defer src="hud.js">', 1, true), "the error names the script: " .. tostring(err))
end)

test("HUD attaches a Liquid Glass backdrop and reveals/hides it with the view", function()
  local mod = loadMod()
  eq(d.world.glassRadius, SIZES["shell-radius"], "the glass is rounded as the page's #shell is")
  eq(d.world.shadow, false, "HUD webview drops its own shadow")
  mod.open()
  eq(d.world.backdropAlpha, 0, "backdrop starts hidden until painted")
  say({ action = "painted", opening = 1 })
  eq(d.world.backdropAlpha, 1, "backdrop reveals on paint")
  say({ action = "cancel" })
  eq(d.world.calls[#d.world.calls - 1], "backdrop:hide", "backdrop hides before webview")
  eq(d.world.calls[#d.world.calls], "hide", "webview hides after backdrop")
end)

h.finish()
