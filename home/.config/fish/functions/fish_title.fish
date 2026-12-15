function fish_title
    # Idle: "fish: " and the prompt's short path, e.g. "fish: ~/d/proj";
    # while a command runs, its name, e.g. "vim". A space after the colon, as
    # nvim's "nvim: init.lua" has (until 2026-11-13 there was none), and
    # "fish:~/x" read like scp's host:path.
    set out ""
    if test (status current-command) = fish
        set out "fish: "(prompt_pwd)
    else
        set out (status current-command)
    end
    echo $out
end
