# `~/hov-shared`: one Dropbox folder on every machine

`~/hov-shared` holds the same files on each machine that has it, and in Dropbox under
`Apps/<app name>/`: `scripts/hov_shared_sync.sh` keeps the two in step. It is opt-in. Once
per machine, log in to Dropbox, then turn the folder on.

## 1. The Dropbox app, once for all machines

Use a Dropbox app of your own, of type "App folder": a machine's token then reaches
that folder and nothing else of the account. Create it as in
<https://rclone.org/dropbox/#get-your-own-dropbox-app-id>, with the redirect URI
`http://localhost:53682/`.

## 2. The login, on each machine

On a Mac:

```bash
rclone config    # new remote, named dropbox, with the app's key and secret
```

For a Linux box with no browser, run it through a tunnel from a machine that has one,
and open the link with `/auth?state=` there:

```bash
ssh -L 53682:localhost:53682 <host>
rclone config
```

- To redo a login that failed: `rclone config reconnect dropbox:`, colon included.
- "Address already in use" on the Mac is that tunnel, which a shared ssh connection keeps
  after the session ends: `ssh -O cancel -L 53682:localhost:53682 <host>`.

## 3. The folder

```bash
sudo loginctl enable-linger $USER    # Linux only: sync while logged out too
~/.dotfiles/scripts/hov_shared_sync.sh setup
```

On Linux this needs the Pushover credentials in `~/.config/pushover/`, from the private
dotfiles.

## Day to day

`hov_shared_sync.sh` with no argument syncs at once. Its header has the rest: conflicts,
deletions and the log.

When two syncs in a row have failed, and when they work again after that, you are told
once: by a notification on a Mac, on your phone (Pushover) from Linux. Each machine guards
against mass deletions by itself, so a large one let through with `force` may need it on
the others too.

## Grammar slips in it

Where a machine has `~/hov-shared`, the `prompt-grammar` mod copies its files to
`~/hov-shared/grammar/<machine>/` after each prompt with slips. Each entry starts with up
to 200 characters of the prompt, so those reach Dropbox too. The copy goes one way: an
edit there is undone by the next one.
