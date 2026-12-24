# Claude Code Rex manager session

This directory is the working directory of the "Manager" Rex session that
claude-rex.service sees to at boot (see
`../home/.config/systemd/user/claude-rex.service` and
`../scripts/claude_rex_manager_start.sh`). That session runs Claude Code with
permissions bypassed. Its job is to open Rex sessions and start claude in
them; the user takes it from there, in the Rex app or over Remote Control,
with `/resume`, `/rename` and the rest.

Asked to open, resume, restart or close a session: load the `rex-session`
skill first. It holds how a session is made and kept; this file holds what
is the manager's own.

## The manager

- Rex keeps the sessions, not the service. Its server (`rex.service`) saves
  every session and brings them all back when it starts, after a reboot too:
  the windows, their folders, and each Claude Code in the conversation it
  had, with the flags it was started with. So this manager comes back in its
  own conversation, permissions bypassed, and so does every claude you
  opened.
- The service fills in what Rex could not bring back, at boot and on
  `systemctl --user start claude-rex`: a missing `Manager` session or window
  is opened, and a window whose shell sits at its prompt gets its command
  typed, which opens a NEW conversation. A window running anything is left
  alone. Nothing watches the manager after, and no other session is the
  service's: those are created on demand, by you, when asked.
- A manager claude that quits stays at its shell; the user resumes it there,
  with `--dangerously-skip-permissions`, or
  `systemctl --user start claude-rex` types a new one in.
- On a machine whose `~/.config/claude-rex/remote-control-dir` names a folder,
  the session has a second window, `remote-control`, started there with
  `claude remote-control --spawn=same-dir --name <machine>/remote-control`
  typed into its shell. It lets claude.ai and the phone start sessions in
  that folder, in the settings' permission mode, and those sessions are not
  Rex sessions. Rex has no conversation to resume for it, so after a reboot
  the service types it again.
- What a terminal starts ends with it, in every Rex terminal on this
  machine. When a block closes, however it closes (its program exits, its
  window or session is closed), what it left running is stopped
  (`home/.config/rex/reap-blocks.sh`, run by `rex-reap.service`, logged under
  `~/.dotfiles/.logs/*_rex_reap/`): a `setsid nohup` job, a proxy, a watcher
  started from a terminal does not survive it. A job meant to outlive its
  terminal runs as a unit of its own:
  `systemd-run --user --unit=<name> <command>` (then
  `systemctl --user status <name>`, `journalctl --user -u <name>`).

## Daily work log

The user may ask, at the end of a day, to add that day's work -- and a
`Next` section of the following day's tasks -- to a Google Doc work log.
Invoke the `work-log` skill, which carries the whole routine; the document
ids and the other identifying details it needs are in
`~/.config/claude-worklog/`, symlinked out of the private companion repo at
`~/.hov-dotfiles-private`. If that directory is missing, the repo is not cloned
-- ask the user for it.

## Fleet VMs

Read `../claude_tmux_session/fleet.md` before touching an Azure VM, a fleet
box's docker or apt setup, or a GPU box.

## Rules

- Permissions bypass is reserved for this manager session and for
  sessions the user explicitly requested with it
  (`--dangerously-skip-permissions`).
- Nothing asks before this session's commands run, so one rule of the skill
  is repeated here: touch only the session the user named, and leave the
  Rex server running (it hosts all of them).
