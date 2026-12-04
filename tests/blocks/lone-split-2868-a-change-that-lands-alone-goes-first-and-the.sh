# #2868: a change that must land alone (it moves runs-on) was refused from a
# round of several and left for a drain in which it was the only green one.
# Now it goes first, alone, and the rest go straight after it in the same
# round, without waiting for its checks, when their classes stay clear of its.
section 'lone_split (#2868: a change that lands alone goes first, and the rest do not wait for its checks)'
ls_tab=$(printf '\t')
ls_lib="$root/templates/scripts/ci/queue/lone.sh"
eq "a round with no lone change stays as it was" "" "$(. "$ls_lib"; lone_split "71${ls_tab}no${ls_tab}web
72${ls_tab}no${ls_tab}core" "docs specs status")"
eq "a lone change whose classes stay clear of the rest's goes first, and the rest straight after" "alone 70
rest 71 72" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}web
72${ls_tab}no${ls_tab}core" "docs specs status")"
eq "when the rest touch the CI too, the round stays as it was" "" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}ci web" "docs specs status")"
eq "a rest of only rerun-free classes never holds it back" "alone 70
rest 71" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}docs" "docs specs status")"
eq "a rest with a change of no known class keeps the round as it was" "" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}other" "docs specs status")"
eq "nothing else to land: nothing to split" "" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}yes${ls_tab}ci" "docs specs status")"
eq "a second lone change is left for a later round, never put in the rest" "alone 70
rest 72" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}yes${ls_tab}ci
72${ls_tab}no${ls_tab}web" "docs specs status")"
eq "the drain's line names the lone change and the rest, in plain words" "#70 changes which machines a build asks for, so it lands alone first; the other 2 (#71 #72) go straight after it, without waiting for its checks, since they touch different parts." "$(. "$ls_lib"; lone_split_said 70 "71 72")"
eq "with one other, it names that one" "#70 changes which machines a build asks for, so it lands alone first; #71 goes straight after it, without waiting for its checks, since they touch different parts." "$(. "$ls_lib"; lone_split_said 70 "71")"
# round_land: what the drain runs for a round, with git and the queue stubbed.
ls_log="$SUITE_TMP_ROOT/lone.log"
ls_land() { (. "$ls_lib"; base=main; rules=""; log_file=$ls_log; flaky_dir=$SUITE_TMP_ROOT/lone-flaky; mkdir -p "$flaky_dir"; round=3; say() { printf 'say %s\n' "$*"; }; sh() { shift; printf '%s\n' "$*"; }; lone_rows() { printf '%s\n' "$ls_rows"; }; round_land "$1" "$2"; printf '%s\n' "$round_out"); }
eq "one green change lands serially, as before" "--serial --base main 70" "$(ls_rows=""; ls_land 1 "70")"
eq "several with no lone change land as one batch, as before" "--batch --base main 71 72 73" "$(ls_rows="71${ls_tab}no${ls_tab}web"; ls_land 3 "71
72
73")"
eq "a lone change goes first, alone, with its reason, and the rest as a batch in the same round" "say round 3: #70 changes which machines a build asks for, so it lands alone first; the other 2 (#71 #72) go straight after it, without waiting for its checks, since they touch different parts.
--serial --base main --because must-land-alone 70
--batch --base main 71 72" "$(ls_rows="70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}web
72${ls_tab}no${ls_tab}core"; ls_land 3 "70
71
72" | sed '/^$/d')"
# #3059, decided: when the lone change is sent through its checks again, the
# rest land first and a later drain lands it. The round never waits for its
# run, and never lands it after the batch in the same round: landing it ahead
# of the batch would cost the batch a second run, or the rest a wait on main.
ls_land_rerun() { (. "$ls_lib"; base=main; rules=""; log_file=$ls_log; flaky_dir=$SUITE_TMP_ROOT/lone-flaky; mkdir -p "$flaky_dir"; round=3; say() { :; }; sh() { shift; case "$*" in *must-land-alone*) printf '#70 updated: CI runs again\n' ;; *) printf '%s\n' "$*" ;; esac; }; lone_rows() { printf '%s\n' "$ls_rows"; }; round_land "$1" "$2"; printf '%s\n' "$round_out"); }
eq "a lone change sent through its checks again: the rest land as a batch at once, and it is not landed again in the round" "#70 updated: CI runs again
--batch --base main 71 72" "$(ls_rows="70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}web
72${ls_tab}no${ls_tab}core"; ls_land_rerun 3 "70
71
72" | sed '/^$/d')"
eq "the queue's notes say why the rest land first" "1" "$(grep -c 'Why the rest land first when its checks run again' "$root/templates/scripts/ci/QUEUE.md")"
eq "with one other, that one lands serially after it" "--serial --base main --because must-land-alone 70
--serial --base main 71" "$(ls_rows="70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}web"; ls_land 2 "70
71" | grep -v '^say' | sed '/^$/d')"
eq "when their classes meet, the lone change stays in the batch, which refuses it as before" "--batch --base main 70 71" "$(ls_rows="70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}ci"; ls_land 2 "70
71")"
eq "the drain lands each round through round_land" "1 1" "$(grep -c 'round_land "\$n" "\$pick"; tried_why_record' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c '\. "\$here/queue/lone.sh"' "$root/templates/scripts/ci/merge-queue.sh")"
eq "the plugin's and the project's copies of lone.sh agree" "same" "$(cmp -s "$ls_lib" "$root/../scripts/ci/queue/lone.sh" && echo same || echo differ)"

