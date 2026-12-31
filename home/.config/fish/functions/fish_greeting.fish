# -c heads the quote with its database, so you know where to find more:
#   (pratchett)        -> `fortune pratchett` for another
#   %                  dropped
#   <quote>
# A line that is "%" alone is never part of a quote: it is the separator
# between quotes in fortune's own files.
# cowsay -n keeps the quote's own line breaks (fortunes are pre-wrapped,
# widest line 80); without it cowsay rewraps to 40 columns and mangles
# poems and chat logs.
function fish_greeting
    fortune -c | string match -v -- % | cowsay -n
end
