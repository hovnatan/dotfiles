function y --wraps yazi --description 'yazi, changing to the last directory on exit (Q keeps cwd)'
    set -l tmp (mktemp -t "yazi-cwd.XXXXXX"); or return
    command yazi $argv --cwd-file="$tmp"
    set -l rc $status
    if read -z cwd <"$tmp"; and test -n "$cwd"; and test "$cwd" != "$PWD"
        builtin cd -- "$cwd"
    end
    rm -f -- "$tmp"
    return $rc
end
