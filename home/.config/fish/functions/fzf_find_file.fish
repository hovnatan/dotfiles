function fzf_find_file --description 'Replace the current token with files picked in fzf from under it (ctrl-o)'
    set -l token (commandline -tx)[1]
    set -l dir .
    set -l query $token
    if test -n "$token"
        set dir (string replace -r '(?<=.)/+$' '' -- $token)
        while not test -d $dir
            set dir (path dirname -- $dir)
        end
        if test $dir != . -o (string sub -l 1 -- $token) = .
            set query (string sub -s (math (string length -- $dir) + 1) -- $token | string trim -l -c /)
        end
    end

    # fzf runs fd itself so that it can kill it on exit. Fed through a pipe,
    # fd can walk on after fzf exits, and fish waits for the whole pipeline.
    set -lx FZF_FIND_FILE_DIR $dir
    set -lx FZF_DEFAULT_COMMAND 'fd -IHp --ignore-file ~/.config/fd/ignore . "$FZF_FIND_FILE_DIR"'
    set -l layout --height=40%
    set -q TMUX; and set layout --tmux bottom,40%
    # Not the path scheme's pathname tiebreak, which prefers a match in the
    # last path element: fd ends a folder with a slash, leaving that element
    # empty, so `proj` ranked proj/ below files under it named proj_*.
    set -l preview '[ -d {} ] && ls -la -- {} || head -n 100 -- {}'
    set -l picked (fzf $layout --reverse -m --scheme=path --tiebreak=length \
        --with-shell 'sh -c' --query $query \
        --preview $preview --preview-window 'right,50%,hidden,wrap' \
        --bind 'ctrl-/:toggle-preview')

    set -q picked[1]
    and commandline -rt -- (string join ' ' -- (string escape -- $picked))' '
    commandline -f repaint
end
