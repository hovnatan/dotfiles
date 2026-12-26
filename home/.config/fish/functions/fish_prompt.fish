function fish_prompt --description 'Write out the prompt'
    set -l last_status $status

    set -l normal (set_color normal)

    set -l color_cwd $fish_color_cwd
    set -l suffix '❯'
    if contains -- "$USER" root toor
        set suffix '#'
        set -q fish_color_cwd_root; and set color_cwd $fish_color_cwd_root
    end
    set -l cwd (set_color $color_cwd)

    set -l prompt_status
    if test $last_status -ne 0
        set prompt_status ' ' (set_color $fish_color_status) "[$last_status]" "$normal"
    end

    # Not a transient prompt (fish_transient_prompt): the machine's name on past
    # prompts marks in the scrollback where each command began.
    #
    # Two lines, the command on the second: the path is whole, and a command
    # starts in the same column whatever the path.
    set -l prpwd (prompt_pwd --dir-length 0)
    set -l host (machine_name)
    # "mbp:~/.dotfiles", as scp and rsync take it.
    set -l left (string join '' $cwd "$host:" (set_color --bold) $prpwd $normal '  '$__git_prompt_text $prompt_status)

    # The timer ends one column short of the edge, under the tmux bar's clock
    # (status-right ends in a space, tmux's status.conf):
    #
    #   bar      ...   19 Nov 12:01 EST |
    #   prompt   0.014s   19 Nov 11:59:20 |
    #
    # A line too narrow for both goes without it.
    set -l right (prompt_right_side)
    set -l gap (math $COLUMNS - 1 - (string length --visible -- "$left$right"))
    if test -n "$right"; and test $gap -ge 3
        set left $left(string repeat -n $gap ' ')$right
    end
    echo $left
    echo -n "$cwd$suffix$normal "
end
