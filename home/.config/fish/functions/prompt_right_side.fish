function prompt_right_side --description "The right end of the prompt's first line"
    # user@host, the active virtualenv, and the last command's timer
    # (config.fish, __command_timer), three spaces apart, e.g.
    # "user@mbp   (.venv)   ↑ 3m 14.341s  13 Nov 00:18:05". fish_prompt places
    # it; fish's own fish_right_prompt can only be on the prompt's last line.
    set -l dim (set_color --dim)
    set -l normal (set_color normal)
    set -l host (machine_name)
    set -l items "$dim$USER@$host$normal"

    if set -q VIRTUAL_ENV
        set -a items (set_color blue)"("(path basename "$VIRTUAL_ENV")")"$normal
    end

    # The timer is a margin note, so it is quieter than the output beside it:
    # the default foreground, dimmed (SGR 2, faint). That is how Claude Code
    # prints its "Resume this session with:" line on exit, so the two read
    # alike, and it needs no colour per theme: the terminal fades whatever
    # foreground it has (Ghostty: faint-opacity, 0.5 by default, about
    # 9c957f on Gruvbox Light). It was blue until 2026-11-19, the colour of
    # ls's directories, and read as content.
    if test -n "$__command_timer_str"
        set -a items "$dim↑ $__command_timer_str$normal"
    end

    string join '   ' $items
end
