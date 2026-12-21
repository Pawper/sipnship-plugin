section 'a halving mark never names a change that has landed or closed (queue, #4964)'
# A red batch's half carries a mark naming the changes still to run. Maya's rooftop-garden app: the mark names #26,
# which landed since it was written, and #28, still open.
hm_q="$root/templates/scripts/ci/queue"
# hm_run CHAIN PREV [STATES]: halving_advance with GitHub saying each change's state from STATES, "N=words" a space.
hm_run() { ( . "$hm_q/halving.sh"; hm_states=${3:-}
    gh() { hm_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\).*#\1#p'); case " $hm_states " in *" $hm_n=landed "*) echo "closed true false" ;; *" $hm_n=closed "*) echo "closed false false" ;; *" $hm_n=paused "*) echo "open false true" ;; *" $hm_n=unread "*) return 1 ;; *) echo "open false false" ;; esac; }
    batch_half_run() { echo "run [$1] then [$2]"; return 0; }; halving_started() { return 1; }
    queue_note_post() { :; }; batch_suspect() { echo "blamed $1"; }; batch_line() { :; }; halving_say() { echo x; }
    halving_advance "$1" "$2" "frost.test" ) 2>&1; }
eq "a landed change is left out and said why, and the half asks only for the other" "#26 is left out of the halves still to run: it has already landed.
run [28] then []" "$(hm_run 'sib:26,28' 1 '26=landed')"
eq "a closed one and a paused one are left out too" "#26 is left out of the halves still to run: it has been closed.
#27 is left out of the halves still to run: it is paused.
run [28] then []" "$(hm_run '26,27,28' 1 '26=closed 27=paused')"
eq "a chain left empty ends with nothing asked for" "#26 is left out of the halves still to run: it has already landed." "$(hm_run 'sib:26' 0 '26=landed')"
eq "an empty entry goes on to the next one" "#26 is left out of the halves still to run: it has already landed.
run [30] then []" "$(hm_run 'sib:26|30' 1 '26=landed')"
eq "a half that lost a change is run, never blamed by comparison" "#26 is left out of the halves still to run: it has already landed.
run [28] then []" "$(hm_run 'sib:26,28' 0 '26=landed')"
eq "a whole lone sibling after a landed half is still the one at fault" "1" "$(hm_run 'sib:28' 0 | grep -c '^blamed 28')"
eq "a change that cannot be read is kept" "run [26 28] then []" "$(hm_run '26,28' 1 '26=unread')"
