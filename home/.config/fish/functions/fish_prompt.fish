function fish_prompt --description 'Write out the prompt'
    set -l last_status $status

    set -l normal (set_color normal)

    # Hack; fish_config only copies the fish_prompt function (see #736)
    if not set -q -g __fish_classic_git_functions_defined
        set -g __fish_classic_git_functions_defined

        function __fish_repaint_user --on-variable fish_color_user --description "Event handler, repaint when fish_color_user changes"
            if status --is-interactive
                commandline -f repaint 2>/dev/null
            end
        end

        function __fish_repaint_host --on-variable fish_color_host --description "Event handler, repaint when fish_color_host changes"
            if status --is-interactive
                commandline -f repaint 2>/dev/null
            end
        end

        function __fish_repaint_status --on-variable fish_color_status --description "Event handler; repaint when fish_color_status changes"
            if status --is-interactive
                commandline -f repaint 2>/dev/null
            end
        end

        function __fish_repaint_bind_mode --on-variable fish_key_bindings --description "Event handler; repaint when fish_key_bindings changes"
            if status --is-interactive
                commandline -f repaint 2>/dev/null
            end
        end

        # initialize our new variables
        if not set -q __fish_classic_git_prompt_initialized
            set -qU fish_color_user; or set -U fish_color_user -o green
            set -qU fish_color_host; or set -U fish_color_host -o cyan
            set -qU fish_color_status; or set -U fish_color_status red
            set -U __fish_classic_git_prompt_initialized
        end
    end

    set -l color_cwd
    set -l prefix
    switch $USER
        case root toor
            if set -q fish_color_cwd_root
                set color_cwd $fish_color_cwd_root
            else
                set color_cwd $fish_color_cwd
            end
            set suffix '#'
        case '*'
            set color_cwd $fish_color_cwd
            set suffix '%'
    end

    set -l prompt_status
    if test $last_status -ne 0
        set prompt_status ' ' (set_color $fish_color_status) "[$last_status]" "$normal"
    end

    # The machine's name in a block, e.g. " mbp ", on every prompt, past ones
    # included: a landmark to find in the scrollback where each command began
    # and the last one's output ended. The same over ssh as here. The block is
    # the terminal's own background a fifth of the way to its foreground, the
    # name in its foreground: a faint filled block in whatever theme the
    # terminal has. Asked of the terminal once a shell, and again when fish
    # sees it turn light or dark; a theme changed within light or within dark
    # shows in the next shell. A terminal that does not report its colours
    # ("unknown") gets the name in plain text.
    # Tried and left: a fixed tan (gruvbox bg2, right in that theme alone),
    # red (the exit status's [127] and the bell's colour), gruvbox purple
    # (kitschy), inverse video (too heavy). Not a transient prompt
    # (fish_transient_prompt) either: it shrank past prompts to
    # "<cwd> % <command>" and took the landmark with it.
    if test "$__prompt_block_theme" != "$fish_terminal_color_theme"
        set -g __prompt_block_theme $fish_terminal_color_theme
        set -g __prompt_block
        if contains -- "$fish_terminal_color_theme" light dark
            set -l colors (string split ' ' -- (~/.dotfiles/scripts/terminal_colors.sh))
            and set __prompt_block (set_color -b (blend_color $colors 20) $colors[2])
        end
    end
    set -l prpwd (prompt_pwd)
    set -l host (machine_name)
    set -l gitpr (__fish_git_prompt)
    echo -n -s $__prompt_block " $host " $normal ' ' (set_color $color_cwd) $prpwd $normal $gitpr $normal $prompt_status "$mode_str" " "
    echo -n "% "
end
