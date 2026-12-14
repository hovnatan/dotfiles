function blend_color --description 'blend_color <rrggbb> <rrggbb> <percent>: the colour that far from the first to the second'
    set -l out
    for i in 1 3 5
        set -l from (math 0x(string sub -s $i -l 2 -- $argv[1]))
        set -l to (math 0x(string sub -s $i -l 2 -- $argv[2]))
        set -a out (printf '%02x' (math -s0 "round($from + ($to - $from) * $argv[3] / 100)"))
    end
    string join '' $out
end
