section 'a late CI passed is named with its cause (queue, #4869)'
# A batch's eight parts passed on the line and "CI passed" was written twenty minutes later, with the time named nowhere.
ls_lib="$root/templates/scripts/ci/signoff-lib.sh"
ls_of() { ( . "$ls_lib"; signoff_stretch "$(printf "$1")" ); }
ls_parts='status\tCI part: checks\tsuccess\t1000\tPassed\nstatus\tCI part: shell-1\tsuccess\t1400\tPassed\nstatus\tCI passed\tpending\t900\tWaiting for SipNShip'\''s line to check this change\n'
eq "a line that never wrote it, checks run again later: from the first pass of each part" "1200	SipNShip's line never wrote it, and it came only when the checks were run again" "$(ls_of "${ls_parts}run\ttests (shell-1)\tsuccess\t2500\t2000\nstatus\tCI passed\tsuccess\t2600\tEvery check that ran is green.\n")"
eq "a line that wrote it late" "300	SipNShip's line wrote it late" "$(ls_of "${ls_parts}status\tCI passed\tsuccess\t1700\tPassed: every part\n")"
eq "a final step that waited for a machine" "600	its final step waited for a machine" "$(ls_of 'run\ttests (shell-1)\tsuccess\t1000\t500\nrun\tchecks\tsuccess\t900\t500\nrun\tCI passed\tsuccess\t1600\t1590\n')"
eq "within two minutes nothing is said" "" "$(ls_of "${ls_parts}status\tCI passed\tsuccess\t1500\tPassed\n")"
eq "nothing is said while it is not written" "" "$(ls_of "$ls_parts")"
eq "the queue's log names the batch and the time" 'batch #57: "CI passed" was written 5m 0s after its last part passed: SipNShip'\''s line wrote it late.' "$( ( . "$ls_lib"; say() { echo "$*"; }; gh() { case "$*" in *statuses*) printf 'status\tCI part: checks\tsuccess\t1400\tPassed\nstatus\tCI passed\tsuccess\t1700\tPassed\n' ;; esac; }; signoff_stretch_say abc123 57 ) )"
for ls_f in queue/batch.sh queue/old-batch.sh; do
  eq "$ls_f names it when a batch lands" "1" "$(grep -c 'signoff_stretch_say "' "$root/templates/scripts/ci/$ls_f")"
done
# Cost reads it from the published landing (#5295): the batch's rows carry how late and why, a batch on time carries neither.
ls_q=$(mktemp -d)
( . "$ls_lib"; flaky_dir="$ls_q"; say() { :; }; gh() { case "$*" in *statuses*) printf 'status\tCI part: checks\tsuccess\t1400\tPassed\nstatus\tCI passed\tsuccess\t1700\tPassed\n' ;; esac; }; signoff_stretch_say abc123 57 )
eq "the late one is kept for Cost" "300	late" "$(cat "$ls_q/passed-late.tsv")"
( . "$ls_lib"; flaky_dir="$ls_q"; say() { :; }; gh() { :; }; signoff_stretch_say abc124 58 )
eq "a batch on time leaves none behind" "" "$(cat "$ls_q/passed-late.tsv")"
ls_row() { ( . "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "$(printf "$1")" "" "" "" "" idle "" "" "" 2026-10-22T19:00:00Z ) | grep -o '"landed":\[[^]]*\]'; }
eq "a late batch's landing says how late and why, an unsaid column moving nothing" '"landed":[{"number":12,"title":"Watering reminders","how":"batch","at":"2026-10-22T18:05:00Z","lockSeconds":5,"batchSeconds":900,"gatherSeconds":4,"passedLateSeconds":300,"passedLateCause":"late"}]' "$(ls_row '12\tWatering reminders\tbatch\t2026-10-22T18:05:00Z\t-\t5\t900\t4\t300\tlate')"
eq "one on time says neither" '"landed":[{"number":12,"title":"Watering reminders","how":"batch","at":"2026-10-22T18:05:00Z","lockSeconds":5,"batchSeconds":900,"gatherSeconds":4}]' "$(ls_row '12\tWatering reminders\tbatch\t2026-10-22T18:05:00Z\t-\t5\t900\t4\t0\t')"
