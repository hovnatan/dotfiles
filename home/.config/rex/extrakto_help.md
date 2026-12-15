# extrakto in Rex

Shift-Cmd-F opens fzf over what is on screen in the tab's panes. Type a few
characters to find your pick with a fuzzy match.

- *enter* pastes the pick into the pane the key was pressed in.
- *tab* copies it to the clipboard.
- *ctrl-o* opens it on the machine Rex's app is on: a URL in the browser, a
  file in its app.
- *ctrl-e* opens it in `$EDITOR`, by typing the command at the prompt of the
  pane the key was pressed in.
- *shift-tab* marks an entry, to pick several.
- *esc* or *ctrl-c* closes the picker, and so does Shift-Cmd-F.

Two keys change what is listed, and keep what you typed:

- *ctrl-f* changes the filter:
  - *word*: words of five characters or more
  - *all*: paths, URLs and quoted strings, each named
  - *line*: whole lines
- *ctrl-g* changes the area:
  - *tab*: the panes of this tab
  - *session*: the panes of every tab of this session
  - *server*: the panes of every session on this session's machine

Each pane gives its screen and the ten lines above it. A pane running a
full-screen program gives that program's screen.

The filters are `home/.config/tmux/extrakto/extrakto.conf`, shared with the tmux
picker; add your own in `~/.config/extrakto/extrakto.conf`. The keys are at the
top of `home/.config/rex/extrakto_rex.py`.
