function fish_prompt --description 'Write out the prompt'
    set -l last_status $status

    set -l normal (set_color normal)

    set -l color_cwd $fish_color_cwd
    set -l suffix '>'
    if contains -- "$USER" root toor
        set suffix '#'
        set -q fish_color_cwd_root; and set color_cwd $fish_color_cwd_root
    end
    set -l bold_cwd (set_color --bold $color_cwd)

    set -l prompt_status
    if test $last_status -ne 0
        set prompt_status ' ' (set_color $fish_color_status) "[$last_status]" "$normal"
    end

    # A blank line above each prompt separates it from the previous command's
    # output; two lines below it, the command on the last so the path stays
    # whole and every command starts in the same column.
    echo
    set -l prpwd (prompt_pwd --dir-length 0)
    set -l left (string join '' $bold_cwd $prpwd $normal $__git_prompt_text $normal $prompt_status)

    # The right side ends one column short of the edge, under the tmux bar's
    # clock (status-right ends in a space, tmux's status.conf):
    #
    #   bar      ...   19 Nov 12:01 EST |
    #   prompt   user@mbp   ↑ 0.014s  19 Nov 11:59:20 |
    #
    # A line too narrow for both goes without it.
    set -l right (prompt_right_side)
    set -l gap (math $COLUMNS - 1 - (string length --visible -- "$left$right"))
    if test -n "$right"; and test $gap -ge 3
        set left $left(string repeat -n $gap ' ')$right
    end
    echo $left
    echo -n "$suffix "
end
