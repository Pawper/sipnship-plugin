section 'held steps, recorded on the pull request'
. "$root/templates/scripts/ci/batch-lib.sh"
hs_fx="$root/tests/fixtures/queue-held-steps"
eq "the open waits are read from the comments; one marked done is not" "176	merge-main	garden-4	merge main in
177	wake	-	push the watering fix" "$(after_marks "$(cat "$hs_fx/comments.txt")")"
eq "a mark is read back as written, a bar in its words a space" "180	wake	-	water at six not seven" "$(after_marks "$(after_mark 180 'water at six' - 'water at six | not seven')")"
eq "merge main, in any words, is the queue's own step" "merge-main merge-main merge-main wake" "$(after_step merge-main) $(after_step 'Merge main in') $(after_step 'merge main') $(after_step 'push the fix')"
eq "the mark is one line, a line break or an arrow in the words cannot end it" "1" "$(after_mark 181 wake garden-4 "$(printf 'push\nthe --> fix')" | grep -c '^<!-- merge-queue:after 181 wake garden-4 | push the fix -->$')"
eq "the newest wait on the same pull request counts" "176	wake	-	push the fix" "$(after_marks "$(printf '%s\n%s' "$(after_mark 176 merge-main garden-4 'merge main in')" "$(after_mark 176 wake - 'push the fix')")")"
eq "a done mark closes every wait on that one" "" "$(after_marks "$(printf '%s\n%s' "$(after_mark 176 merge-main - x)" "$(after_done_mark 176)")")"
eq "not landed yet: nothing" "" "$(after_action merge-main no no)"
eq "landed, merge main: merge" "merge" "$(after_action merge-main yes no)"
eq "landed, merge main, while other CI runs: wait a drain" "" "$(after_action merge-main yes yes)"
eq "landed, another step: wake its session, CI or not" "wake wake" "$(after_action wake yes no) $(after_action wake yes yes)"
eq "the wake line names the session and the step" "Wake: #188 waited for #176, which has landed; session garden-4 takes the step now: push the fix" "$(after_wake_line 188 176 garden-4 'push the fix')"
eq "with no session named, its agent" "Wake: #188 waited for #176, which has landed; its agent takes the step now: push the fix" "$(after_wake_line 188 176 - 'push the fix')"
eq "the queue's note closes the wait it acted on" "0 1" "$(after_marks "$(printf '%s\n%s' "$(after_mark 176 merge-main - x)" "$(after_note merged 176)")" | wc -l | tr -d ' ') $(after_note wake 176 'push the fix' | grep -c 'merge-queue:after-done 176')"
eq "held steps run before unsticking, at the drain's end" "1" "$(sed -n '/deploy_if_due "\$d_begin"/,/|| unstick_one/p' "$mq_all" | grep -c '^  .*drain_over_budget.* || held_steps$')"
eq "a held step's merge reuses GitHub's update-branch, once a drain's end" "1 1" "$(sed -n '/^held_steps()/,/^}/p' "$mq_all" | grep -c 'pulls/\$hs_pr/update-branch') $(sed -n '/^held_steps()/,/^}/p' "$mq_all" | grep -c 'held_merged=yes$')"
eq "only labelled pull requests have their comments read" "1" "$(sed -n '/^held_steps()/,/^}/p' "$mq_all" | grep -c 'index("queue:after")')"
# A held change that waits on another is not updated when that one lands; the same change without the hold is.
. "$root/templates/scripts/ci/queue/rules-serial.sh"
hh_run() (
  flaky_dir=$(mktemp -d); gh_err="$flaky_dir/err"; tab=$(printf '\t'); held_merged=no; hh_log="$flaky_dir/log"; : > "$hh_log"
  eval "$(sed -n '/^held_steps()/,/^}/p' "$root/templates/scripts/ci/queue/held.sh")"
  gh() {
    case "$*" in
      *u001f*) printf '188\037%s\037Frost dates for each bed\n' "$HH_LABELS" ;;
      *'select([.labels'*) echo 188 ;;
      *issues/188/comments*) after_mark 176 merge-main - 'merge main in' ;;
      *merged_at*) echo 2026-11-12T08:00:00Z ;;
    esac
  }
  gh_write() { printf '%s\n' "$*" >> "$hh_log"; }
  say() { :; }; rate_stop() { :; }; sync_worktree() { :; }; pr_field() { :; }; pr_rollup() { echo green; }
  held_steps
  grep -c 'update-branch' "$hh_log"; cut -f1,2 "$flaky_dir/after.tsv" | tr '\t' '>'
)
eq "a held change waiting on a landed one keeps its wait and is not updated" "0
188>176" "$(HH_LABELS=queue:after,queue:hold hh_run)"
eq "the same change without the hold has main merged in" "1" "$(HH_LABELS=queue:after hh_run | head -n 1)"
eq "the command posts the mark and the label through REST" "1 1 0" "$(grep -c 'issues/\$pr/comments' "$root/templates/scripts/ci/wait-for.sh") $(grep -c "labels\[\]=queue:after" "$root/templates/scripts/ci/wait-for.sh") $(grep -c 'gh pr \|gh issue ' "$root/templates/scripts/ci/wait-for.sh")"
eq "the command refuses a missing number" "2" "$(sh "$root/templates/scripts/ci/wait-for.sh" 188 >/dev/null 2>&1; echo $?)"
hs_json=$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "$(printf '176\tFrost dates for each bed\tserial\t2026-10-31T22:00:00Z\tno\n177\tEmpty beds show a planting hint\tserial\t2026-10-31T22:10:00Z\tyes\n178\tBeds can be renamed\tserial\t2026-10-31T22:20:00Z\t')" "" "" "$(printf 'abc1234\tgreen')" "" idle "" "" "" 2026-10-31T23:00:00Z "" "$(printf '188\t176\tmerge-main\tgarden-4\tmerge main in\n190\t177\twake\t-\tpush the fix')")
eq "the published landings say which ship nothing, and say nothing when unknown" "false|true|undefined" "$(printf '%s' "$hs_json" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(j.landed.map(l=>String(l.ships)).join("|"))})')"
eq "the published waits carry the step, its words and the session" '188>176 merge-main garden-4 merge main in|190>177 wake null push the fix' "$(printf '%s' "$hs_json" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(j.waits.map(w=>`${w.number}>${w.after} ${w.step} ${w.session} ${w.words}`).join("|"))})')"
eq "no waits publish an empty list" '"waits":[]' "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "" "" "" "$(printf 'abc1234\tgreen')" "" idle "" "" "" 2026-10-31T23:00:00Z | grep -o '"waits":\[[^]]*\]')"
eq "publish-state asks the deploy gate per landing and passes the waits" "1 1" "$(grep -c 'deploy-gate.sh" --ships "\$ls_sha^1" "\$ls_sha"' "$root/templates/scripts/ci/publish-state.sh") $(grep -c '"\$rush_tsv" "\$waits_tsv")' "$root/templates/scripts/ci/publish-state.sh")"

