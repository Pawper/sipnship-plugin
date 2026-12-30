section 'a change the queue will not land sends an agent with the queue'"'"'s reason, or asks the builder (#3064)'
# The case: Wednesday morning, "Frost alerts" in Maya's rooftop-garden app was green from 3:43 AM and every drain refused it
# until 7:28 AM, and nobody was sent, because the drive's look read only red checks.
. "$root/templates/scripts/ci/queue/passed.sh"; . "$root/templates/scripts/ci/queue/note-post.sh"; . "$root/scripts/drive/refused-lib.sh"; . "$root/templates/scripts/ci/ask-lib.sh"
rf_t=$(printf '\t')
eq "the queue's reasons read as the dashboard's words, with whose step each is" "migration release-out release worktree migration-pattern none" "$(for w in 'it adds migration packages/service/migrations/0026_frost_alerts.sql, which is not in the manual in SETUP.md; run it' 'it releases 1.4.1, but main is already at 1.4.0 and the newest release tag is 1.4.1; make it 1.4.2, one above' 'it releases 1.4.1, but main is already at 1.4.2 and the newest release tag is 1.4.0; make it 1.4.3, one above' 'its worktree has 2 uncommitted file(s) outside .scratch/, first: src/beds/frost.ts' 'it adds db/m/0001.sql under a migrations folder that the migration glob in x' 'its run is queued'; do k=$(refusal_plain "$w" | cut -f1); printf '%s ' "${k:-none}"; done | sed 's/ $//')"
eq "the note says the row's words and carries the head commit's mark" "The queue will not land this: its worktree has 2 files not yet committed. Commit them, or move them aside; the queue tries it again on its own.|<!-- queue-refused worktree abc188 -->" "$(refused_note "$(refusal_plain 'its worktree has 2 uncommitted file(s) outside .scratch/, first: x')" abc188 | sed '/^$/d' | tr '\n' '|' | sed 's/|$//')"
rf_dir=$SUITE_TMP_ROOT/refused; mkdir -p "$rf_dir/bin" "$rf_dir/q"
cat > "$rf_dir/bin/gh" <<'RFGHEOF'
#!/bin/sh
# A stand-in for gh api: pulls in $FAKE/pulls, each head's checks in $FAKE/checks, comments in $FAKE/comments-N, an issue's labels in $FAKE/labels-N.
[ "$1" = auth ] && exit 0
shift; method=GET; url=; body=
asked="$*"
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) body=${2#body=}; shift ;; repos/*) url=$1 ;; esac; shift; done
[ ! -d "$FAKE/q" ] || printf '%s\n' "$method $url (asked: $(printf '%s' "$asked" | cut -c1-80 | head -n 1))" >> "$FAKE/calls"
case "$method $url" in
  "GET repos/{owner}/{repo}/pulls?state=open"*) cat "$FAKE/pulls" ;;
  "GET repos/{owner}/{repo}/pulls/"*) printf 'abc188\n' ;;
  "GET repos/{owner}/{repo}/commits/"*"/check-runs"*) cat "$FAKE/checks" ;;
  "GET repos/{owner}/{repo}/commits/"*) cat "$FAKE/pushed" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/issues/comments?since="*) ;;
  "GET repos/{owner}/{repo}/issues/"*"/comments"*) n=${url#*issues/}; cat "$FAKE/comments-${n%%/*}" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/issues/"*) cat "$FAKE/labels-${url#*issues/}" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/git/matching-refs/"*) ;;
  "POST repos/{owner}/{repo}/issues/"*"/comments") n=${url#*issues/}; printf '%s\n' "$body" >> "$FAKE/posted-${n%%/*}" ;;
esac
RFGHEOF
chmod +x "$rf_dir/bin/gh"
rf_out=$(printf '#187 merged serially: alone\n#188 refused: its worktree has 2 uncommitted file(s) outside .scratch/, first: src/beds/frost.ts\n#189 refused: its run is queued\n')
# This once failed on a runner with no note and no word of why: the step drops every error. So it is traced, and the
# trace and the stand-in's calls are printed only when the count is wrong (#6353).
(set -x; flaky_dir=$rf_dir/q; export FAKE="$rf_dir"; PATH="$rf_dir/bin:$PATH"; QUEUE_NOTE_POST_LOADED=0; gh_write() { gh "$@"; }; refused_tell "$rf_out"; refused_tell "$rf_out") 2>"$rf_dir/tell.trace"
rf_left="$(grep -c '^<!-- queue-refused worktree abc188 -->' "$rf_dir/posted-188" 2>/dev/null) $(cat "$rf_dir/posted-189" 2>/dev/null | wc -l | tr -d ' ')"
[ "$rf_left" = "1 0" ] || rf_left="$rf_left
calls to the stand-in:
$(cat "$rf_dir/calls" 2>&1)
recorded as told:
$(cat "$rf_dir/q/refused-told.tsv" 2>&1)
errors the step kept:
$(cat "$rf_dir/q/refused-tell.err" 2>&1)
trace of the step:
$(tail -n 80 "$rf_dir/tell.trace" 2>&1)"
eq "the queue leaves one note on the change it refused, once for its head commit, and none for a wait" "1 0" "$rf_left"
eq "the drain leaves it from the same record it keeps the reason in" "1 1" "$(sed -n '/^tried_why_record()/,/^}/p' "$root/templates/scripts/ci/queue/passed.sh" | grep -c 'refused_tell "\$1"') $(diff "$root/templates/scripts/ci/queue/passed.sh" "$root/../scripts/ci/queue/passed.sh" >/dev/null 2>&1 && echo 1 || echo differs)"
rf_note="1764084480${rf_t}$(refused_note "$(refusal_plain 'its worktree has 2 uncommitted file(s) outside .scratch/, first: x')" abc188 | tr '\n' ' ')"
rf_words="The queue will not land this: its worktree has 2 files not yet committed. Commit them, or move them aside; the queue tries it again on its own."
eq "the refusal of this head commit is read, and an older head's is not" "worktree${rf_t}1764084480${rf_t}${rf_words}|" "$(refused_of "$rf_note" abc188)|$(refused_of "$rf_note" def999)"
# The reproduction: green, refused, nobody on it, and the look read only red changes.
printf '188\037abc188\037\037\03761\n' > "$rf_dir/pulls"; printf 'completed\tsuccess\n' > "$rf_dir/checks"; printf '%s\n' "$rf_note" > "$rf_dir/comments-188"; printf 'state:in-progress\n' > "$rf_dir/labels-61"
rf_look() { (cd "$rf_dir" && FAKE="$rf_dir" PATH="$rf_dir/bin:$PATH" sh "$root/scripts/drive/fix-owed.sh"); }
eq "a green change the queue refuses, with nobody on it, is owed an agent, with the queue's words as its brief" "fix-refused 188: $rf_words" "$(rf_look)"
printf '%s\n%s\n' "$rf_note" "1764084600${rf_t}$(refused_asked_comment "$rf_words")" > "$rf_dir/comments-188"
eq "never a second while the first is sent: an ask after the refusal is read as somebody on it" "" "$(rf_look)"
printf '%s\n%s\n%s\n' "1764000000${rf_t}$(refused_asked_comment x)" "1764040000${rf_t}$(refused_asked_comment x)" "$rf_note" > "$rf_dir/comments-188"
eq "a refusal that outlived two agents becomes the builder's ask" "refused-ask 188: $rf_words" "$(rf_look)"
printf 'state:waiting-on-owner\n' > "$rf_dir/labels-61"
eq "and once its issue waits on the builder nothing more is printed" "" "$(rf_look)"
printf 'state:in-progress\n' > "$rf_dir/labels-61"
printf '%s\n' "1764084480${rf_t}$(refused_note "$(refusal_plain 'it adds migration m/0026_frost_alerts.sql, which is not yet run in SETUP.md; run it')" abc188 | tr '\n' ' ')" > "$rf_dir/comments-188"
eq "a database change only a person runs sends nobody" "" "$(rf_look)"
printf 'in_progress\t\n' > "$rf_dir/checks"; printf '%s\n' "$rf_note" > "$rf_dir/comments-188"
eq "a change whose checks still run is not read for a refusal" "" "$(rf_look)"
printf '188\037abc188\037queue:hold\037\03761\n' > "$rf_dir/pulls"; printf 'completed\tsuccess\n' > "$rf_dir/checks"
eq "a held change is the builder's, and sends nobody" "" "$(rf_look)"
eq "the sent comment is counted by the service as a try, and by the look as this refusal's" "1 1" "$(refused_asked_comment x | grep -c '^Fix agent asked') $(refused_asks "1${rf_t}$(refused_asked_comment x)" 1 | cut -f1)"
eq "the ask is shaped as every ask is, one choice recommended" "one" "$(refused_ask_body 'Frost alerts for each bed' "$rf_words" | ask_check)"
printf '#!/bin/sh\necho "fix-agent 51"\necho "fix-refused 188: the words"\n' > "$rf_dir/fix.sh"; printf '#!/bin/sh\nexit 0\n' > "$rf_dir/none.sh"
printf '#!/bin/sh\nexit 1\n' > "$rf_dir/bin/gh"
eq "the wake check names the red ones and prints the refused one with its brief, and starts a tick" "fix agents owed: 51
fix-refused 188: the words
start: 2 requests" "$(cd "$rf_dir" && WAKE_QUICK=yes WAKE_FIX_OWED="$rf_dir/fix.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN=/dev/null WAKE_APPROVAL="$rf_dir/none.sh" WAKE_REQUESTS="$rf_dir/none.sh" PATH="$rf_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" | grep -v '^not published')"
eq "the drive skill dispatches it with the queue's words and asks the builder after two" "1 1" "$(grep -c 'fix-refused N: WORDS' "$root/skills/project-drive/SKILL.md") $(grep -c 'refused-ask N: WORDS' "$root/skills/project-drive/SKILL.md")"

# A fix agent is never sent into a folder another agent is working in
# (#3084): a red change whose issue carries a live claim, or whose last
# push is under twenty minutes old, is not owed even once its push alone
# is older than the usual five minutes. The fake gh ignores every --jq
# filter (it just cats a file), so comments-62 is pre-shaped as
# claim_comments' own tsv (id, epoch, body's first line, run) and pushed
# holds the commit date's epoch directly, the way fromdateiso8601 would
# leave it. The wake-check test above left bin/gh as a bare "exit 1" stub;
# put the real stand-in back first.
cat > "$rf_dir/bin/gh" <<'RFGHEOF2'
#!/bin/sh
[ "$1" = auth ] && exit 0
shift; method=GET; url=; body=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) body=${2#body=}; shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/pulls?state=open"*) cat "$FAKE/pulls" ;;
  "GET repos/{owner}/{repo}/commits/"*"/check-runs"*) cat "$FAKE/checks" ;;
  "GET repos/{owner}/{repo}/commits/"*) cat "$FAKE/pushed" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/issues/comments?since="*) ;;
  "GET repos/{owner}/{repo}/issues/"*"/comments"*) n=${url#*issues/}; cat "$FAKE/comments-${n%%/*}" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/issues/"*"/timeline"*) n=${url#*issues/}; cat "$FAKE/timeline-${n%%/*}" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/issues/"*) cat "$FAKE/labels-${url#*issues/}" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/git/matching-refs/"*) ;;
  "GET repos/{owner}/{repo}/actions/runs/"*"/jobs"*) [ ! -f "$FAKE/jobs-fail" ] || exit 1; cat "$FAKE/jobs" 2>/dev/null ;;
  "POST repos/{owner}/{repo}/issues/"*"/comments") n=${url#*issues/}; printf '%s\n' "$body" >> "$FAKE/posted-${n%%/*}" ;;
esac
RFGHEOF2
chmod +x "$rf_dir/bin/gh"
rf_now=$(date +%s)
rf_old=$((rf_now - 1800))
rf_recent=$((rf_now - 180))
printf '190\037def456\037\037\03762\n' > "$rf_dir/pulls"
printf 'completed\tfailure\n' > "$rf_dir/checks"
: > "$rf_dir/comments-190"; : > "$rf_dir/comments-62"
printf '%s\n' "$rf_old" > "$rf_dir/pushed"
eq "a red change, long pushed, nobody on it, is owed as before" "fix-agent 190" "$(rf_look)"
printf '1\t%s\tClaim: drive-9\t\n' "$rf_old" > "$rf_dir/comments-62"
eq "its issue's live claim means it is not owed, though its push is old" "" "$(rf_look)"
: > "$rf_dir/comments-62"
printf '%s\n' "$rf_recent" > "$rf_dir/pushed"
eq "a push under twenty minutes old is not owed either, with no claim at all" "" "$(rf_look)"
printf '%s\n' "$rf_old" > "$rf_dir/pushed"
eq "once the claim is released and the push ages past twenty minutes, it is owed again" "fix-agent 190" "$(rf_look)"
# A change whose checks were only stopped or queued is waiting, never owed a fix (#3876). Reproduced first: the queue
# cancelled five changes' checks to give a batch the machines, and the look named all five as red with nobody on it.
# Job lists as GitHub gives them for one head commit, read through the same stand-in.
printf 'queued\t\nqueued\t\nwaiting\t\n' > "$rf_dir/checks"
eq "every job queued or waiting: not owed" "" "$(rf_look)"
printf 'completed\tcancelled\ncompleted\tcancelled\ncompleted\tskipped\ncompleted\tsuccess\n' > "$rf_dir/checks"
eq "jobs cancelled or skipped with nothing failed: not owed" "" "$(rf_look)"
printf 'completed\tcancelled\ncompleted\tfailure\ncompleted\tskipped\n' > "$rf_dir/checks"
eq "one job really failed beside cancelled ones: owed" "fix-agent 190" "$(rf_look)"
printf 'completed\tcancelled\nin_progress\t\n' > "$rf_dir/checks"
eq "cancelled beside one still running: not owed" "" "$(rf_look)"
printf '#!/bin/sh\n[ "$1" = auth ] && exit 0\nexit 1\n' > "$rf_dir/bin/gh.fail"; mv "$rf_dir/bin/gh" "$rf_dir/bin/gh.ok"; mv "$rf_dir/bin/gh.fail" "$rf_dir/bin/gh"; chmod +x "$rf_dir/bin/gh"
eq "a gh that fails every read owes nothing and ends cleanly" "|0" "$(rf_look)|$(rf_look >/dev/null; echo $?)"
mv "$rf_dir/bin/gh" "$rf_dir/bin/gh.fail"; mv "$rf_dir/bin/gh.ok" "$rf_dir/bin/gh"
# The job list a stopped run really leaves (recorded from this project's own head, names kept): every job cancelled or skipped,
# and the summary job "CI passed" failed, by design, to say "Cancelled, not failed". Stopped, so nothing is owed.
rf_stop=$(printf 'completed\tcancelled\tchecks\t71\ncompleted\tcancelled\tshell (1)\t71\ncompleted\tskipped\tweb\t71\ncompleted\tfailure\tCI passed\t71\n')
printf '%s\n' "$rf_stop" > "$rf_dir/checks"; : > "$rf_dir/jobs"
eq "a stopped run whose summary job failed by design: not owed" "" "$(rf_look)"
# This project's checks job cancels its own run after a check fails, so a really red run can show it cancelled: one of its own
# steps failed, which the run's job list says.
printf '71\tchecks\n' > "$rf_dir/jobs"
eq "the same, but the checks job's own step failed before it cancelled the run: owed" "fix-agent 190" "$(rf_look)"
printf 'completed\tfailure\tchecks\t71\ncompleted\tcancelled\tshell (1)\t71\ncompleted\tfailure\tCI passed\t71\n' > "$rf_dir/checks"; : > "$rf_dir/jobs"
eq "a job that really failed beside the summary: owed" "fix-agent 190" "$(rf_look)"
printf '%s\n' "$rf_stop" > "$rf_dir/checks"
printf 'completed\tfailure\tchecks\t71\ncompleted\tfailure\tCI passed\t71\n' > "$rf_dir/checks"
printf '190\037def456\037queue:paused\037\03762\n' > "$rf_dir/pulls"
eq "a change paused on purpose is never owed an agent, red as it is" "" "$(rf_look)"
printf '190\037def456\037Queue:Paused\037\03762\n' > "$rf_dir/pulls"
eq "the pause is read in any case, as the queue reads it" "" "$(rf_look)"
printf '190\037def456\037\037\03762\n' > "$rf_dir/pulls"
# A cancelled job whose run's job list could not be read is not known: never owed a fix on a guess, since past the late mark every such read is refused.
printf '%s\n' "$rf_stop" > "$rf_dir/checks"; : > "$rf_dir/jobs-fail"
eq "a stopped-looking run whose job list could not be read: not owed this look; read again at the next" "" "$(rf_look)"
mv "$rf_dir/jobs-fail" "$rf_dir/jobs-read"; : > "$rf_dir/jobs"
printf 'completed\tfailure\n' > "$rf_dir/checks"; . "$root/scripts/drive/plan-green-lib.sh"; . "$root/scripts/drive/red-wait-lib.sh"
eq "the reading itself: summary beside stopped, summary alone, timed out, a stopped job with a failed step" "no no|yes yes|yes yes|yes yes" "$(settled_red "$rf_stop") $(any_failed "$rf_stop")|$(settled_red "$(printf 'completed\tsuccess\tchecks\ncompleted\tfailure\tCI passed\n')") $(any_failed "$(printf 'completed\tsuccess\tchecks\ncompleted\tfailure\tCI passed\n')")|$(settled_red "$(printf 'completed\ttimed_out\tweb\n')") $(any_failed "$(printf 'completed\ttimed_out\tweb\n')")|$(settled_red "$(printf 'completed\tcancelled\tchecks\t71\tyes\ncompleted\tfailure\tCI passed\n')") $(any_failed "$(printf 'completed\tcancelled\tchecks\t71\tyes\n')")"
eq "a failed summary beside jobs running again is not red; a fork's run waiting for approval, a stale one or no end yet is not red" "no|no no no|no unknown" "$(any_failed "$(printf 'completed\tsuccess\tlint\nin_progress\t\ttests\ncompleted\tfailure\tCI passed\n')")|$(any_failed "$(printf 'completed\taction_required\tchecks\n')") $(any_failed "$(printf 'completed\tstale\tchecks\n')") $(any_failed "$(printf 'completed\t\tchecks\n')")|$(settled_red "$(printf 'completed\tcancelled\tchecks\t71\tunknown\n')") $(checks_say "$(printf 'completed\tcancelled\tchecks\t71\tunknown\n')" | cut -d' ' -f3)"
eq "the checks' own words: a cancelled job is no failure, a failed one is, a queued one waits" "no no yes|no no yes" "$(settled_red "$(printf 'completed\tcancelled\n')") $(settled_red "$(printf 'queued\t\ncompleted\tfailure\n')") $(settled_red "$(printf 'completed\tcancelled\ncompleted\ttimed_out\n')")|$(any_failed "$(printf 'completed\tcancelled\n')") $(any_failed "$(printf 'completed\tskipped\nqueued\t\n')") $(any_failed "$(printf 'completed\tfailure\nqueued\t\n')")"

# A change the queue set aside for a conflict gets an agent by itself, and "somebody is on it" is true only while an
# agent is working it (#3379). Reproduced first: blocked by a clash, its issue In progress, its agent gone and saying
# so on the change, nobody asked.
. "$root/scripts/drive/fix-side-lib.sh"
cf_old=$((rf_now - 4000)); cf_gone=$((rf_now - 3000)); cf_note=$((rf_now - 2400))
cf_words="Cannot land: it changes the same lines as main. The merge queue could not take this pull request: it conflicts with main in: - \`src/beds/frost.ts\` To resolve it: in this branch's worktree, merge main in."
cf_line="${cf_note}${rf_t}${cf_words}
<!-- merge-queue:unstick clash ghi789 -->"
cf_flat=$(printf '%s' "$cf_line" | tr '\n' ' ')
cf_left="${cf_gone}${rf_t}The agent that opened this change is leaving before its checks ended, because: my run is out of time"
printf '191\037ghi789\037state:blocked\037\03763\n' > "$rf_dir/pulls"
printf 'completed\tsuccess\n' > "$rf_dir/checks"
printf '%s\n%s\n' "$cf_left" "$cf_flat" > "$rf_dir/comments-191"
printf '1\t%s\tClaim: a\t\n2\t%s\tClaim released: a\t\n' "$cf_old" "$cf_gone" > "$rf_dir/comments-63"
printf 'state:in-progress\n' > "$rf_dir/labels-63"
printf '%s\n' "$rf_recent" > "$rf_dir/pushed"
eq "a change set aside for a conflict, its issue In progress, its agent gone, is owed an agent with the queue's words as the brief" "fix-conflict 191: ${cf_words}" "$(rf_look)"
printf '1\t%s\tClaim: a\t\n' "$((rf_now - 60))" > "$rf_dir/comments-63"
eq "a claim still held is somebody on it: no agent" "" "$(rf_look)"
: > "$rf_dir/comments-63"; printf '%s\n' "$rf_recent" > "$rf_dir/pushed"
eq "no claim ever made and a push minutes old is somebody on it" "" "$(rf_look)"
printf '%s\n' "$((rf_now - 1000))" > "$rf_dir/pushed"
eq "a push a quarter hour old with no claim is nobody, so an agent is owed" "1" "$(rf_look | grep -c '^fix-conflict 191: ')"
printf '%s\n%s\n' "$cf_flat" "$((cf_note + 60))${rf_t}$(conflict_asked_comment x)" > "$rf_dir/comments-191"
eq "never a second once an agent was asked after the note" "" "$(rf_look)"
printf '%s\n' "${cf_note}${rf_t}${cf_words} <!-- merge-queue:unstick clash old000 -->" > "$rf_dir/comments-191"
eq "a note for an older head commit is not read" "" "$(rf_look)"
printf '191\037ghi789\037\03763\n' > "$rf_dir/pulls"; printf '%s\n' "$cf_flat" > "$rf_dir/comments-191"
eq "a change not labeled blocked is not read for a clash note" "" "$(rf_look)"
# A conflicting change whose work already landed is replaced, not mended (#5503). The fake gh answers an issue's state from
# labels-N and the merged changes that say they close it from timeline-N.
printf '191\037ghi789\037state:blocked\037\03763,64\n' > "$rf_dir/pulls"; printf '%s\n' "$cf_flat" > "$rf_dir/comments-191"
: > "$rf_dir/comments-63"; : > "$rf_dir/comments-64"; printf '%s\n' "$((rf_now - 1000))" > "$rf_dir/pushed"
printf 'closed\n' > "$rf_dir/labels-63"; printf 'closed\n' > "$rf_dir/labels-64"
printf '205\n' > "$rf_dir/timeline-63"; printf '207\n' > "$rf_dir/timeline-64"
cf_gone_out=$(rf_look)
eq "a conflicting change whose issues were all closed by landed changes is offered no agent" "0" "$(printf '%s\n' "$cf_gone_out" | grep -c '^fix-conflict ')"
eq "it is said to be replaced, and how to end it" "fix-replaced 191: this change has been replaced: everything it set out to do already landed in #205, #207, so no agent is sent. Close it with a comment naming what landed (sh scripts/worktrees.sh close 191 \"replaced by #205, #207, which landed\")." "$cf_gone_out"
printf 'open\n' > "$rf_dir/labels-64"
eq "one issue still open: the agent is owed as before" "1" "$(rf_look | grep -c '^fix-conflict 191: ')"
printf 'closed\n' > "$rf_dir/labels-64"; : > "$rf_dir/timeline-64"
eq "an issue closed with no landed change behind it: the agent is owed as before" "1" "$(rf_look | grep -c '^fix-conflict 191: ')"
printf '207\n' > "$rf_dir/timeline-64"; printf '1\t%s\tClaim: a\t\n' "$((rf_now - 60))" > "$rf_dir/comments-63"
eq "nothing is ended under an agent still on it" "" "$(rf_look)"
eq "a change that closes nothing is never replaced" "" "$(conflict_replaced 191 "" "")"
eq "the wake check prints the replaced line, and the drive skill ends it" "1 1" "$(grep -c 'bring-ahead|fix-replaced' "$root/scripts/drive/wake-check.sh") $(grep -c 'fix-replaced N: WORDS' "$root/skills/project-drive/SKILL.md")"
eq "the note's text is read once with its mark cut off" "${cf_note}${rf_t}${cf_words}" "$(conflict_note_of "$cf_flat" ghi789)"
eq "the sent comment starts as the service counts a try" "1" "$(conflict_asked_comment x | grep -c '^Fix agent asked')"
cf_signs=$(agent_signs "$(printf '1%s\n2%s\n' "${rf_t}Claim: a" "${rf_t}Claim released: a")")
eq "an agent that released its claim has left" "2${rf_t}2" "$cf_signs"
eq "an agent that left is nobody, whatever the clock" "no" "$(agent_on_it "$cf_gone" "$cf_gone" "$rf_now")"
eq "one heard from a minute ago is on it" "yes" "$(agent_on_it "" "$((rf_now - 60))" "$rf_now")"
eq "one not heard from for a quarter hour is nobody" "no" "$(agent_on_it "" "$((rf_now - 900))" "$rf_now")"
eq "a push after it left means a new agent is on it" "yes" "$(agent_on_it "$cf_gone" "$((rf_now - 60))" "$rf_now")"
eq "a press is answered sent when nobody is on it, and never bare when one is" "sent|not-sent: Maya's agent is on it" "$(send_agent_answer no)|$(send_agent_answer yes "Maya's agent is on it")"
eq "the wake check prints the conflict line for the plan" "1" "$(grep -c 'fix-refused|refused-ask|fix-conflict' "$root/scripts/drive/wake-check.sh")"
eq "the drive skill dispatches it and states who owns an issue" "1 1" "$(grep -c 'fix-conflict N: WORDS' "$root/skills/project-drive/SKILL.md") $(grep -c 'is true only while an agent is working it' "$root/skills/project-drive/SKILL.md")"
block_end
