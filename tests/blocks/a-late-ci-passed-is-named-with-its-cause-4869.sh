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
