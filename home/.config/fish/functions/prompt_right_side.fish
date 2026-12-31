function prompt_right_side --description "The right end of the prompt's first line"
    # fish_prompt places it; fish's own fish_right_prompt can only be on the
    # prompt's last line.
    set -l dim (set_color --dim)
    set -l normal (set_color normal)
    set -l host (machine_name)
    set -l items "$dim$USER@$host$normal"

    if set -q VIRTUAL_ENV
        set -a items (set_color blue)"("(path basename "$VIRTUAL_ENV")")"$normal
    end

    if test -n "$__command_timer_str"
        set -a items "$dim↑ $__command_timer_str$normal"
    end

    string join '   ' $items
end
