---
name: pushover
description: "Phone notifications via Pushover. Load when asked to notify, ping or alert my phone, or to send a Pushover message."
---

# Pushover: how to notify my phone

When I ask to be notified on my phone / via Pushover, POST to
`https://api.pushover.net/1/messages.json` using the credentials in
`~/.config/pushover/token` (application API token) and `~/.config/pushover/user`
(user key). Both stay in the private repo
(`~/.dotfiles-private/home/.config/pushover/`, linked by the installer). If
either file is missing on a machine, tell me rather than guessing.

```bash
curl -sf --max-time 10 \
  --form-string "token=$(cat ~/.config/pushover/token)" \
  --form-string "user=$(cat ~/.config/pushover/user)" \
  --form-string "title=<short title>" \
  --form-string "message=<message>" \
  https://api.pushover.net/1/messages.json
```

From Python, stdlib `urllib` does the same (`POST` JSON with
`Content-Type: application/json` and keys `token`, `user`, `title`, `message` —
no dependencies needed). The push at a finished turn nobody looks at
(`~/.dotfiles/home/.claude/mods/session-done/`), Hammerspoon's eye breaks
(`~/.dotfiles/home/.config/Hammerspoon2/pushover.js`) and `push` for shell scripts
(`~/.dotfiles/scripts/lib/notify.sh`) read the same two files. Never print or log the
token or user key.
