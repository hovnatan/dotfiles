---
name: rex-session
description: "Claude Code sessions in Rex: one opened in a folder, or a named conversation resumed in one. Load before creating, restarting or closing a Rex session that runs claude, or typing claude into a Rex terminal."
---

# Rex session: claude in a session of its own

A **session** here is a Rex session on this machine's personal server,
named for the work, whose one window is a plain shell with `claude`
typed into it. You open it; I take it from there, in the Rex app or over
Remote Control, with `/resume`, `/rename` and the rest.

Two names, one work: the Rex session is `<name>` (`eye-breaks`), and the
claude in it is `<machine>/<name>` (`mbp/eye-breaks`), which is what Remote
Control and a phone notification show, across machines. `<machine>` is what
`~/.dotfiles/scripts/machine_name.sh` prints.

`rex skill show` prints Rex's own guide to the rest of its commands.

## Open a session

1. Settle the name and the folder from what I asked. The name is the work's
   (`eye-breaks`), the folder the one I named or the project's. Rex does not
   refuse a name already in use, and finds one in any case: `bench` beside
   `Bench` leaves both out of reach by name. So look first, and when this
   prints `true`, tell me that session exists and stop there:

   ```bash
   rex ls --json | jq --arg n <name> 'any(.sessions[].label; ascii_downcase == ($n | ascii_downcase))'
   ```

2. Create it, and type claude into its shell. Name the terminal by its
   session and its id: a command with no target acts on the terminal you run
   in, and one run from a Rex terminal looks for an id in that terminal's own
   session unless `-s` names another.

   ```bash
   rex new <name> --cwd <folder>
   block=$(rex block ls -s <name> -q --short=false)
   rex send -s <name> -b "$block" "claude -n $(~/.dotfiles/scripts/machine_name.sh)/<name>"
   rex send-key -s <name> -b "$block" enter
   ```

   `-n` is the one flag: `~/.claude/settings.json` starts every claude with
   Remote Control on, the agent view off and auto permission mode. Add
   `--dangerously-skip-permissions` when I asked for permissions bypassed in
   so many words, and only then.
3. Read the terminal, `rex capture -s <name> -b "$block" --trim`, until it
   shows claude's empty prompt box. A folder claude has not opened before
   stops at a trust prompt instead, whose default is `No, exit`. Answer yes
   (`rex send-key -s <name> -b "$block" down`, then `enter`) for a folder I
   named in the request; for any other, ask me first: trusting a folder lets
   its own settings and hooks run on this machine.

Done when the terminal shows the prompt box and you have told me the
session's name.

## Resume a conversation in one

1. Find the conversation's id and folder from the title I gave. Narrow by a
   word of it, then read each match's **current** title, which is the last
   one in its transcript: a transcript keeps the titles it had before, and
   one begun from another conversation keeps that one's too.

   ```bash
   for f in $(grep -l -i '"customTitle":"[^"]*<word>' ~/.claude/projects/*/*.jsonl); do
     printf '%s\t%s\t%s\n' \
       "$(grep -o '"customTitle":"[^"]*"' "$f" | tail -1 | cut -d'"' -f4)" \
       "$(basename "$f" .jsonl)" \
       "$(grep -m1 -o '"cwd":"[^"]*"' "$f" | cut -d'"' -f4)"
   done
   ```

   Each line is title, id, folder. Keep the full `~/.claude/projects/` path
   in the glob: the folders under it start with `-`. With two candidates
   left, show me both and ask.
2. See that no claude has it open. An open one runs in a session of its
   name (`rex ls`), and shows its id on a command line (`pgrep -fl <id>`)
   unless it was picked with `/resume` inside a claude already running.
   Found either way: name that session to me and stop there.
3. Open a session as above, in the conversation's folder, typing
   `claude --resume <id> -n <machine>/<name>`. `<name>`, the Rex session's
   too, is the title less a machine in front of it (`mbp/eye-breaks` and
   `eye-breaks` both give `eye-breaks`). The id, not the title:
   `--resume <title>` opens a picker when the title fits none or several,
   with nobody at the terminal to answer it. The folder, because claude
   files conversations by the folder they ran in.

Done when the terminal shows the end of that conversation above the prompt
box.

## How a session is kept

- **A shell under claude.** Claude is a command typed into the window's
  shell, so a claude that quits or crashes leaves the shell at its prompt
  and the session up, until claude is typed in again. Restarting a claude I
  named is typing it into that shell again.
- **Rex brings it back.** The server saves every session, and when it
  starts again, after a reboot too, each returns with its windows and
  folders, and each claude in the conversation it had, flags included.
  Nothing to do then but look: a claude that had no message yet has no
  conversation to come back to, and returns as its shell.
- **One claude a session.** Further windows are mine: nvim, a shell.
- **Interactive.** The background agents (`claude --bg`, `claude agents`)
  are off on my machines.
- **One server.** Every session is on the personal Rex server, so plain
  `rex ...` reaches them all, and `rex server stop` would stop them all.
  Close a session with `rex kill <name>`, and only the one I named.
- **What a terminal starts ends with it.** A job left running by a closed
  terminal is stopped (`~/.dotfiles/home/.config/rex/reap-blocks.sh`). On
  Linux, one meant to outlive its terminal runs as a unit of its own:
  `systemd-run --user --unit=<name> <command>`.
