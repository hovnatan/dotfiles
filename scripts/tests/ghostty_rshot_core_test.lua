-- ghostty_rshot_core.lua, pure: UTI filter, PNG header, ps/ssh/tmux parsing,
-- upload args.
package.path = assert(arg[1], "pass the repo path") .. "/scripts/tests/?.lua;" .. package.path
local h = require("ghostty_rshot_harness")
local eq, test, makePng = h.eq, h.test, h.makePng
local core = require("ghostty_rshot_core")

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

h.finish()
