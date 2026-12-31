function fish_title
    set out ""
    if test (status current-command) = fish
        set out "fish: "(prompt_pwd --dir-length 2)
    else
        set out (status current-command)
    end
    echo $out
end
