function kp --description "Kill processes (kp [--tcp] [-SIGNAL], default -9)"
    set -l tcp 0
    set -l sig
    for arg in $argv
        if test "$arg" = --tcp
            set tcp 1
        else
            set -a sig $arg
        end
    end
    if test (count $sig) -gt 1
        echo "usage: kp [--tcp] [-SIGNAL]" >&2
        return 2
    end
    test (count $sig) -eq 0; and set sig -9

    set -l pids
    if test $tcp -eq 1
        set pids (lsof -Pwni tcp | sed 1d | fzf -m --reverse --height=40% --header='[kill:tcp]' | awk '!seen[$2]++ {print $2}')
    else
        set pids (ps -ef | sed 1d | fzf -m --reverse --height=40% --header='[kill:process]' | awk '!seen[$2]++ {print $2}')
    end

    if test (count $pids) -gt 0
        kill $sig $pids
    end
end
