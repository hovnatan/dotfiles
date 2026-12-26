# fish_prompt's git part, $__git_prompt_text: the branch at once, its markers
# when a background job has them (git status takes a second in a repo of 130k
# files):
#
#   (main)          the job is running, or: nothing changed, level with upstream
#   (main *+%>)     changed, staged, untracked files; ahead of upstream (< behind)
#   (main|MERGING)  a merge or a rebase under way
status is-interactive; or return

set -g __fish_git_prompt_color green
set -g __fish_git_prompt_color_merging yellow

function __git_prompt_cancel --on-event fish_preexec --on-event fish_exit
    set -e __git_prompt_waiting
    set -q __git_prompt_job; or return
    # Quiet: the job may have ended by itself. Without disown, `jobs` lists it
    # and `exit` asks twice.
    disown $__git_prompt_job 2>/dev/null
    command kill -- -$__git_prompt_job 2>/dev/null
    set -e __git_prompt_job
end

function __git_prompt_start --on-event fish_prompt
    __git_prompt_cancel
    set -g __git_prompt_waiting
    set -l text (fish_git_prompt '(%s)')
    if test -n "$text"
        set -g __git_prompt_text " $text"
    else
        set -g __git_prompt_text
        return
    end

    set -q __git_prompt_file; or set -g __git_prompt_file (mktemp)
    set -l users_last_pid $last_pid
    # full: a process group of its own, which a job started by an event handler
    # does not get otherwise, so that a cancel kills its git too.
    status job-control full
    # No optional locks: a killed git status would leave index.lock behind.
    GIT_OPTIONAL_LOCKS=0 $(status fish-path) --no-config -c '
        set -g __fish_git_prompt_color green
        set -g __fish_git_prompt_color_merging yellow
        set -g __fish_git_prompt_color_flags yellow
        set -g __fish_git_prompt_color_upstream yellow
        set -g __fish_git_prompt_showdirtystate 1
        set -g __fish_git_prompt_showuntrackedfiles 1
        set -g __fish_git_prompt_showupstream auto
        set -g __fish_git_prompt_char_upstream_equal ""
        fish_git_prompt "(%s)"' </dev/null >$__git_prompt_file 2>&1 &
    status job-control interactive
    set -g __git_prompt_job $last_pid
    set -g last_pid $users_last_pid

    function __git_prompt_done --on-process-exit $__git_prompt_job
        # $argv: PROCESS_EXIT <pid> <status>. Never a cancelled job's: fish has
        # no exit event for a disowned one.
        set -e __git_prompt_job
        # One line: git's errors, if any, land in the prompt.
        set -l out (string join ' ' <$__git_prompt_file)
        if test -n "$out"
            set -g __git_prompt_text " $out"
        else
            set -g __git_prompt_text
        end
        test $argv[3] -eq 0; or set -a __git_prompt_text " [git markers: exit $argv[3]]"
        commandline -f repaint
    end
end

# A key that changes directory (alt-left) repaints without a fish_prompt event.
function __git_prompt_cd --on-variable PWD
    set -q __git_prompt_waiting; and __git_prompt_start
end

function __git_prompt_exit --on-event fish_exit
    set -q __git_prompt_file; and rm -f $__git_prompt_file
end
