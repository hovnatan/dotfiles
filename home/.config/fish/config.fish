if status --is-interactive

    # --disable-ai: atuin otherwise binds `?` on an empty line to its hosted
    # AI assistant.
    if type -q atuin
        atuin init fish --disable-up-arrow --disable-ai | source
    else
        echo "config.fish: atuin not found, so ctrl-r is fish's own search and history is not recorded; it comes from nix/flake.nix: nix profile upgrade nix" >&2
    end

    if type -q zoxide
        zoxide init fish | source
    else
        echo "config.fish: zoxide not found, so z and zi are unavailable; it comes from nix/flake.nix: nix profile upgrade nix" >&2
    end

    if type -q nvim
        set -gx EDITOR nvim
    else
        set -gx EDITOR vim
    end

    set -g fish_cursor_default block
    set -g fish_cursor_insert line
    set -g fish_cursor_visual block

    set -g fish_color_cwd blue

    set -g fish_color_command normal
    set -g fish_color_error normal
    set -g fish_color_param normal
    set -g fish_color_autosuggestion normal --dim
    set -g fish_color_search_match normal --bold

    # No desktop notification on purpose: it doubled the dock count and tmux
    # dropped it for hidden panes. Same behaviour as the zsh hook in
    # .zshrc.shared.
    function __bell_on_long_command --on-event fish_postexec
        test "$CMD_DURATION" -gt 1000; or return
        printf '\a'
    end

    # Workaround for a Claude Code bug (seen in 2.1.289): cancelling the
    # `claude --resume` picker (Esc) exits with the cursor parked mid-frame,
    # without erasing the frame below it. zsh's prompt clears to the end of
    # the screen and hides it; fish (and bash) draw the prompt in place and
    # leave the rest of the session list under it. Return to column 0 and
    # erase to the end of the screen after any `claude` command. After a
    # clean exit the cursor already sits on an empty line, so this is a no-op.
    # Drop once https://github.com/anthropics/claude-code/issues/99718 is fixed.
    function __clear_after_claude --on-event fish_postexec
        string match -rq '^\s*claude(\s|$)' -- $argv[1]; or return
        printf '\r\e[J'
    end

    bind -M insert \cg forget
    bind ctrl-o fzf_find_file
    bind -M insert ctrl-o fzf_find_file

    abbr rsync "rsync -a --info=progress2"
    abbr ll "ls -aslh"
    abbr n nvim
    if type -q nvim
        function vim --wraps nvim
            nvim $argv
        end
    end
    if type -q gls
        function ls --wraps gls --description 'List contents of directory using GNU ls'
            set -l opts --color=auto
            isatty stdout; and set -a opts -F
            command gls $opts $argv
        end
    end
    abbr da "docker exec -it (docker ps | head -n 2 | tail -n 1 | awk '{print \$1}') /bin/bash"
    abbr dotup "~/.dotfiles/scripts/update.sh"
    abbr df "df -h"
    abbr du "du -h"
    abbr tl "tmux list-sessions"
    abbr tc "tmux capture-pane -pJ -S - | nvim -R '+set ft=log|set nowrap|set foldlevel=99' '+norm G' --"
    abbr jc "journalctl -b --no-pager | nvim -R '+set ft=log|set nowrap|set foldlevel=99' '+norm G' --"
    abbr rgh "rg --hidden --no-ignore-vcs"
    abbr bc "bc -l"
    abbr rf "rm -rfvI"
    abbr h htop
    abbr hh "htop -u $USER"
    abbr p python
    abbr pd "python3 -m ipdb -c continue"
    abbr hm "history merge"
    abbr rfc "source ~/.config/fish/config.fish"
    abbr ... "../.."
    abbr sv "source .venv/bin/activate.fish"
    abbr xt "TERM=xterm-256color"

    set -gx VIRTUAL_ENV_DISABLE_PROMPT 1

    # Set here, at the command's end, not in prompt_right_side: a prompt is
    # redrawn (resize, repaint), and the time must stay the finish time.
    function __command_timer --on-event fish_postexec
        set -l ms $CMD_DURATION
        set -l total (math "floor($ms / 1000)")
        set -l units (math "floor($total / 86400)") d \
            (math "floor($total % 86400 / 3600)") h \
            (math "floor($total % 3600 / 60)") m
        set -l parts
        for i in (seq 1 2 (count $units))
            if test (count $parts) -gt 0; or test $units[$i] -gt 0
                set -a parts $units[$i]$units[(math $i + 1)]
            end
        end
        set -a parts (printf '%d.%03ds' (math "$total % 60") (math "$ms % 1000"))
        set -g __command_timer_str (string join ' ' $parts)"  "(date '+%d %b %T')
        set -g __command_timer_fresh 1
    end

    # An empty Enter runs nothing and fires no fish_postexec, so without this
    # its prompt would repeat the last command's time as if it were its own.
    # fish_prompt (the event) comes once per new prompt, after fish_postexec,
    # not on a repaint: the first prompt after a command keeps the time, any
    # later one clears it.
    function __command_timer_expire --on-event fish_prompt
        if set -q __command_timer_fresh
            set -e __command_timer_fresh
        else
            set -g __command_timer_str
        end
    end

end
