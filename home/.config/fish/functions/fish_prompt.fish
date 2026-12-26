function fish_prompt --description 'Write out the prompt'
    set -l last_status $status

    set -l normal (set_color normal)

    set -l color_cwd $fish_color_cwd
    set -l suffix '❯'
    if contains -- "$USER" root toor
        set suffix '#'
        set -q fish_color_cwd_root; and set color_cwd $fish_color_cwd_root
    end

    set -l prompt_status
    if test $last_status -ne 0
        set prompt_status ' ' (set_color $fish_color_status) "[$last_status]" "$normal"
    end

    # The machine's name in a block, e.g. " mbp ", on every prompt, past ones
    # included: a landmark to find in the scrollback where each command began
    # and the last one's output ended. The same over ssh as here. The block is
    # a theme's own colours, its background a fifth of the way to its
    # foreground with the name in the foreground; gruvbox's and flexoki's pairs
    # are the tmux bar's (colors-<theme>.conf). No terminal says which theme it
    # draws, so ~/.dotfiles/theme names it. Light or dark is the terminal's own
    # report, and one that reports none ("unknown") gets the name in plain text.
    # Tried and left: the terminal asked for its colours at each shell's start
    # (a script, a test and a lost keystroke for one block), red (the exit
    # status's [127] and the bell's colour), gruvbox purple (kitschy), inverse
    # video (too heavy). Not a transient prompt (fish_transient_prompt) either:
    # it shrank past prompts to "<cwd> % <command>" and took the landmark with
    # it.
    read -l theme <~/.dotfiles/theme
    set -l block
    switch "$theme $fish_terminal_color_theme"
        case 'gruvbox light'
            set block (set_color -b d5c4a1 3c3836)
        case 'gruvbox dark'
            set block (set_color -b 504945 ebdbb2)
        case 'flexoki light'
            set block (set_color -b cecdc3 100f0f)
        case 'flexoki dark'
            set block (set_color -b 403e3c cecdc3)
        case 'gruvbox *' 'flexoki *'
        case '*'
            echo "fish_prompt: ~/.dotfiles/theme says '$theme', which is neither gruvbox nor flexoki" >&2
    end
    # Two lines, the command on the second: the path is whole, and a command
    # starts in the same column whatever the path.
    set -l prpwd (prompt_pwd --dir-length 0)
    set -l host (machine_name)
    set -l left (string join '' $block " $host " $normal ' ' (set_color $color_cwd) $prpwd $normal $__git_prompt_text $normal $prompt_status)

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
    echo -n (set_color $color_cwd)"$suffix$normal "
end
