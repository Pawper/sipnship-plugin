# #2868: a change that must land alone (it moves runs-on) was refused from a
# round of several and left for a drain in which it was the only green one.
# Now it goes first, alone, and the rest go straight after it in the same
# round, without waiting for its checks, when their classes stay clear of its.
section 'lone_split (#2868: a change that lands alone goes first, and the rest do not wait for its checks)'
ls_tab=$(printf '\t')
. "$root/templates/scripts/ci/queue/shared-batch.sh"
ls_lib="$root/templates/scripts/ci/queue/lone.sh"
eq "a round with no lone change stays as it was" "" "$(. "$ls_lib"; lone_split "71${ls_tab}no${ls_tab}web
72${ls_tab}no${ls_tab}core" "docs specs status")"
eq "a lone change whose classes stay clear of the rest's goes first, and the rest straight after" "alone 70
rest 71 72" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}web
72${ls_tab}no${ls_tab}core" "docs specs status")"
eq "when the rest touch the CI too, it still goes first, and the rest wait for the next pass (#5063)" "alone 70
rest 71
after" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}ci web" "docs specs status")"
eq "a rest of only rerun-free classes never holds it back" "alone 70
rest 71" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}docs" "docs specs status")"
eq "a rest with a change of no known class waits for the next pass" "alone 70
rest 71
after" "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}other" "docs specs status")"
eq "nothing else to land: it goes alone, with no rest" "alone 70
rest " "$(. "$ls_lib"; lone_split "70${ls_tab}yes${ls_tab}ci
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
# #5063: a lone change goes first on the pass after it was refused, whatever else is green, and no batch is built around it.
eq "when their classes meet, the lone change still goes first and alone, and no batch is built this pass" "say round 3: #70 changes which machines a build asks for, so it lands alone first; #71 goes in the next pass, since they touch the same parts and must not move main under its checks.
--serial --base main --because must-land-alone 70" "$(ls_rows="70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}ci"; ls_land 2 "70
71" | sed '/^$/d')"
eq "the oldest lone change among three green ones goes first, alone, and the other two wait" "--serial --base main --because must-land-alone 70" "$(ls_rows="70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}ci
72${ls_tab}no${ls_tab}ci web"; ls_land 3 "70
71
72" | grep -v '^say' | sed '/^$/d')"
eq "the same on the next pass with two new green changes" "--serial --base main --because must-land-alone 70" "$(ls_rows="70${ls_tab}yes${ls_tab}ci
73${ls_tab}no${ls_tab}ci
74${ls_tab}no${ls_tab}ci"; ls_land 3 "70
73
74" | grep -v '^say' | sed '/^$/d')"
eq "its refusal line says when it will go" "1" "$(grep -c 'it lands alone on the next pass' "$root/templates/scripts/ci/queue/choose.sh")"
eq "the batch's pairing leaves a refused change out of it" "yes" "$(grep -q 'case "$refused_alone " in' "$root/templates/scripts/ci/queue/batch.sh" && echo yes)"
eq "the drain lands each round through round_land" "1 1" "$(grep -c 'round_land "\$n" "\$pick"; tried_why_record' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c '\. "\$here/queue/lone.sh"' "$root/templates/scripts/ci/merge-queue.sh")"
eq "the plugin's and the project's copies of lone.sh agree" "same" "$(cmp -s "$ls_lib" "$root/../scripts/ci/queue/lone.sh" && echo same || echo differ)"

# #5075: while a lone change's checks run again for its turn, no batch is built from changes that share its classes.
ls_now=$(date +%s)
ls_wait() { (. "$ls_lib"; base=main; rules=""; flaky_dir=$SUITE_TMP_ROOT/lone-wait; mkdir -p "$flaky_dir"; printf '70\told\t%s\n' "$1" > "$flaky_dir/update-inflight.tsv"; pick="71
72"; pr_field() { echo new; }; pr_rollup() { echo "$2" >/dev/null; echo "$ls_roll"; }; runs_on_blocks() { echo why; }; say() { :; }; lone_rows() { printf '%s\n' "$ls_rows"; }; lone_wait_pick; printf '%s|%s\n' "$(printf '%s' "$pick" | tr '\n' ' ')" "$lone_wait_line"); }
ls_rows="70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}ci web
72${ls_tab}no${ls_tab}core"
ls_roll=pending
eq "its checks running: the change sharing its classes is held, the other still batches, and one plain line names it" "72|#70 changes which machines a build asks for and its checks are running again for its turn alone (since $(date -d "@$((ls_now - 60))" '+%-I:%M %p' 2>/dev/null || date -r "$((ls_now - 60))" '+%-I:%M %p')); no batch is built from changes that touch the same parts until they finish." "$(ls_wait $((ls_now - 60)))"
ls_roll=red
eq "its run gone red: nothing is held" "71 72|" "$(ls_wait $((ls_now - 60)))"
ls_roll=pending
eq "its run past the time a batch's run is allowed: nothing is held" "71 72|" "$(ls_wait $((ls_now - 4000)))"
# #7464: a change asked to land next is in the next batch, whatever lands alone.
ls_asked() { (. "$ls_lib"; base=main; rules=""; log_file=$ls_log; flaky_dir=$SUITE_TMP_ROOT/lone-asked; mkdir -p "$flaky_dir"; round=3; say() { :; }; sh() { shift; printf '%s\n' "$*"; }; lone_rows() { printf '%s\n' "$ls_rows"; }; rush_asked() { printf '%s ' $ls_ask; }; round_land "$1" "$2"; printf '%s\n' "$round_out" | sed '/^$/d'); }
ls_rows="71${ls_tab}no${ls_tab}ci
70${ls_tab}yes${ls_tab}ci
72${ls_tab}no${ls_tab}web"
ls_ask="71"
eq "the asked change lands in one batch with the other green one, and the change that lands alone waits a pass and is told why" "--batch --base main 71 72
#70 changes which machines a build asks for, so it lands on its own; it waits one pass, since #71 was asked to land next." "$(ls_asked 3 "71
70
72")"
eq "with only the asked change beside it, the asked one lands and the other waits" "--serial --base main 71" "$(ls_rows="71${ls_tab}no${ls_tab}ci
70${ls_tab}yes${ls_tab}ci"; ls_asked 2 "71
70" | head -n 1)"
eq "a lone change that was itself asked first still goes first, alone" "--serial --base main --because must-land-alone 70" "$(ls_ask="70"; ls_rows="70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}ci"; ls_asked 2 "70
71" | head -n 1)"
eq "the wait for a lone change's re-run never holds the asked one" "71 72" "$(ls_rows="70${ls_tab}yes${ls_tab}ci
71${ls_tab}no${ls_tab}ci web
72${ls_tab}no${ls_tab}core"; ls_roll=pending; rush_asked() { echo 71; }; ls_wait $((ls_now - 60)) | cut -d'|' -f1)"
unset -f rush_asked
eq "the drain narrows its pick through lone_wait_pick" "1" "$(grep -c 'lone_wait_pick' "$root/templates/scripts/ci/merge-queue.sh")"
