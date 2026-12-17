function diffview --wraps "git diff" --description "Diffview: diffview [main...|HEAD~2|--cached] [-- path]; :DiffviewClose returns to the shell"
    set -l args (string replace --all ' ' '\\ ' -- $argv)
    nvim -c "DiffviewOpen $args" -c tabonly -c "autocmd User DiffviewViewClosed qall"
end
