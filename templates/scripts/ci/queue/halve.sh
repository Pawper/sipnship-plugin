#!/bin/sh
# A red batch finds its member by halving. Sourced by scripts/ci/merge-queue.sh; functions only. The pure rules
# (batch_halves, halving_next, halving_say) are in rules-batch.sh. The red batch's pull request is closed by the
# caller; here each half runs as a batch of its own, so a red half halves itself in turn. When the first half lands
# green and the second is one pull request, that one is the culprit without another run, and waits for a new push.

# batch_failed_test BRANCH: the first failing test of the batch's latest run,
# read from its log, or nothing.
batch_failed_test() {
  bft_run=$(latest_run "$1"); bft_id=${bft_run%%	*}
  [ -n "$bft_id" ] || return 0
  failed_tests_from_log "$(gh run view "$bft_id" --log-failed 2>/dev/null)" | head -n 1
}

# batch_failed_all BRANCH: every failing test of the batch's latest run, one a
# line, read from its log, or nothing.
batch_failed_all() {
  bfa_run=$(latest_run "$1"); bfa_id=${bfa_run%%	*}
  [ -n "$bfa_id" ] || return 0
  failed_tests_from_log "$(gh run view "$bfa_id" --log-failed 2>/dev/null)"
}

# batch_culprit MEMBERS FAILED: the one member whose changed files the FAILED
# tests follow (a failed test names a file the member changed, or its file
# name), read with each member's files from GitHub, or nothing when none or
# more than one member matches: then the batch halves as before. MEMBERS is
# pull request numbers, space or line separated.
batch_culprit() {
  [ -n "$2" ] || return 0
  bc_hits=$(for bc_pr in $1; do
    printf '%s\t%s\n' "$bc_pr" "$(gh api "repos/{owner}/{repo}/pulls/$bc_pr/files?per_page=100" --jq '[.[].filename] | join(" ")' 2>/dev/null | tr -d '\r')"
  done | redmain_diff_fixes "$2")
  [ "$(printf '%s\n' "$bc_hits" | grep -c .)" -eq 1 ] || return 0
  printf '%s\n' "$bc_hits"
}

# culprit_say PR WHERE: the card of a member the failed tests named.
culprit_say() {
  printf 'Its tests failed when tested with the others, so it was taken out and its agent is fixing it. The rest are landing.%s%s\n' "${2:+ (The failing test: $2.)}" "${3:+ It went red together with $3; once one of them has landed it is tried again by itself.}"
}

# batch_failed_why BRANCH: why the batch's latest run went red, in one line:
# the failing test (file and name), else the failed jobs by name, else nothing.
batch_failed_why() {
  bfw_test=$(batch_failed_test "$1")
  if [ -n "$bfw_test" ]; then printf '%s\n' "$bfw_test"; return 0; fi
  bfw_run=$(latest_run "$1"); bfw_id=${bfw_run%%	*}
  [ -n "$bfw_id" ] || return 0
  jobs_of "$bfw_id" | awk -F'\t' -v s="${QUEUE_SUMMARY_CHECK:-CI passed}" '$3 == "failure" && $1 != s { j = j (j == "" ? "" : ", ") $1 } END { if (j != "") print "job " j }'
}

# batch_suspect PR [WHY]: the failure points at this change, so it waits for a
# new push, or for what failed to pass when run again (red_again). The head its batch tested (red_tested_head) goes in refs/queue/redhold/PR (queue/red.sh) and the local cache suspects.tsv; the drain leaves out
# a change whose head is still that commit (drop_suspects), so the same
# change is not tried again, together with the others, for the same failure.
# Beside it, red-batches.tsv keeps "PR, head commit, main's commit, WHY" so the
# drive's plan does not propose a drain for the same commits on the same main
# (the plan reads it; scripts/drive/red-batch-lib.sh) and names WHY, the
# failing test, as the cause.
batch_suspect() {
  [ "$(red_blames "$2")" = yes ] || return 0
  bs_sha=$(red_tested_head "$1")
  [ -n "$bs_sha" ] || return 0
  printf '%s\t%s\n' "$1" "$bs_sha" >> "$flaky_dir/suspects.tsv" 2>/dev/null || true; red_remote_hold "$1" "$bs_sha" # and on GitHub, where every drain reads it
  # || true: a base the checkout has not fetched (a shallow or renamed
  # base) answers nothing, not a batch to abort over.
  bs_main=$(git rev-parse -q --verify "origin/${base:-main}" 2>/dev/null) || true
  printf '%s\t%s\t%s\t%s\n' "$1" "$bs_sha" "$bs_main" "$(printf '%s' "$2" | tr '\t\r\n' '   ' | cut -c1-300)" >> "$flaky_dir/red-batches.tsv" 2>/dev/null || true
}

# red_batch_common ROWS: ROWS are red-batches.tsv lines (PR, head, main, WHY).
# When two or more different pull requests went red alone on the same main
# for the same non-empty WHY, that one cause is printed as "WHY<TAB>PR PR ...":
# the change is not what fails, main is. Nothing otherwise. Only the newest
# row of each pull request counts, and only those on the newest main seen.
red_batch_common() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    NF >= 4 && $4 != "" { why[$1] = $4; mn[$1] = $3; if (!($1 in ord)) ord[$1] = ++n; last = $1 }
    END {
      if (last == "") exit
      m = mn[last]
      for (p in why) if (mn[p] == m) { k = why[p]; c[k]++; list[k] = list[k] (list[k] == "" ? "" : " ") p }
      for (k in c) if (c[k] >= 2) { print k "\t" list[k]; exit }
    }'
}

# red_batch_main_cause: every member of the red batches went red alone on the
# same test on the same main, so main is the likely cause, not the changes:
# say so and open the red-main issue (once) so the plan names it as fix-main.
red_batch_main_cause() {
  [ -s "$flaky_dir/red-batches.tsv" ] || return 0
  rbm_c=$(red_batch_common "$(cat "$flaky_dir/red-batches.tsv")")
  [ -n "$rbm_c" ] || return 0
  rbm_why=$(printf '%s' "$rbm_c" | cut -f1); rbm_prs=$(printf '%s' "$rbm_c" | cut -f2 | sed 's/ / #/g')
  rbm_issue=$(main_red_issue)
  if [ -n "$rbm_issue" ]; then
    echo "#$rbm_prs each went red alone on the same test ($rbm_why), so main is the likely cause; the red-main issue #$rbm_issue is already open."
    return 0
  fi
  command -v self_issue_say >/dev/null 2>&1 || . "$here/self-issue-lib.sh"; rbm_new=$(self_issue_say main-red "main is red" "The queue's batch went red, and each of #$rbm_prs went red alone on the same test: $rbm_why. Because every one fails the same way on the same main, main is the likely cause, not those changes. A pull request that fixes it, with Closes on this issue, lands first." ci-red "$(state_label ready "$(project_label_form)")" 2>/dev/null | cut -d' ' -f1)
  echo "#$rbm_prs each went red alone on the same test ($rbm_why), so main is the likely cause${rbm_new:+; opened the red-main issue #$rbm_new}."
}

# main_red_issue: the number of the open issue labeled ci-red, or nothing. A
# batch that goes red while main is already red is red for main's reasons: no
# member is blamed and none is landed on its pull request checks, which do not
# run the tests. Stale even with an open issue: the newest finished full check
# of the newest commit on main passed (the ci workflow's newest completed run
# on that sha, read from the answer's workflow_runs, #7259), whatever the label
# says; none finished yet is still red. Two full checks for one commit, a
# minute apart, once finished in either order: the newest finished one decides,
# even while the older, slower twin's failure is the only thing reported (#3117).
main_red_issue() {
  mri_issue=$(gh api "repos/{owner}/{repo}/issues?labels=ci-red&state=open&per_page=1" --jq '.[0].number // ""' 2>/dev/null | tr -d '\r')
  [ -n "$mri_issue" ] || { echo ""; return 0; }
  mri_sha=$(git rev-parse -q --verify "origin/${base:-main}" 2>/dev/null) || mri_sha=""
  if [ -n "$mri_sha" ]; then
    mri_passed=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?head_sha=$mri_sha&per_page=10" --jq '[.workflow_runs[] | select(.status == "completed")] | sort_by(.created_at) | last | .conclusion == "success"' 2>/dev/null | tr -d '\r')
    [ "$mri_passed" != true ] || { echo ""; return 0; }
  fi
  echo "$mri_issue"
}

# batch_red BRANCH CARRIED DROPPED: the batch's run is not green. With two or
# more members, halve; with one, say so. Always ends the queue run (exit).
# A member the failure points at is never landed here: it waits for a new
# push, and a half that is one pull request gets its own full run (batch.sh).
batch_red() {
  br_dropped=$3
  br_members=$(printf '%s' "$2" | cut -f1 | sed '/^$/d' | tr '\n' ' ')
  # || true: grep -c exits 1 when it counts zero lines (no members carried),
  # and that empty count is a real answer, not a reason to abort the batch.
  br_n=$(printf '%s\n' $br_members | grep -c .) || true
  br_test=$(batch_failed_test "$1"); br_why=$br_test; [ -n "$br_why" ] || br_why=$(batch_failed_why "$1")
  [ -z "$br_test" ] || echo "The batch's full run failed at: $br_test"
  [ -n "$br_why" ] || br_why=$(red_failed_checks "$(check_lines "${batch_sha:-}" 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}") # a run whose log cannot be read still names the checks that failed
  [ -n "$br_why" ] || ! command -v line_failed_why >/dev/null 2>&1 || br_why=$(line_failed_why "$(line_statuses "${batch_sha:-}")") # and on the line, the parts (#4846)
  ! batch_body_failed "$1" || exit 1; ! command -v red_batch_mark >/dev/null 2>&1 || red_batch_mark "$br_members" # a body rule failing on the batch's own text is not main or a member (#7073); else what failed is run once more for whoever is held (#5470)
  main_same=""; ! command -v main_red_check >/dev/null 2>&1 || main_red_check "$1"; br_main=$(main_red_issue); [ -n "$br_main" ] || [ "$(red_blames "$br_why")" != yes ] || red_streak_note # counted for the stop after three red batches in a row (#4373)
  if [ -n "$br_main" ] && [ "$br_n" -eq 1 ] && [ -z "$main_same" ] && [ "$(prove_once_on "$rules")" = yes ]; then br_one=$(echo $br_members)
    # A batch of one on a red main is the fix for it, or a change pressed to land now (#3863): it is recorded and told
    # once, so it is not tried again until a new push.
    echo "The batch run is not green while main is red (issue #$br_main); nothing merged."
    batch_suspect "$br_one" "${br_why:-its batch of one went red}"; red_hold "$br_one" "${br_why:-its batch of one went red}" # a batch of one has no one else to blame, so it is held even when no reason can be read
    batch_line "$br_one" "dropped" "its own test run went red while main is also red, so the failure may be main's; it waits for a new push"
    exit 1
  elif [ -n "$br_main" ]; then
    echo "Main is already red (issue #$br_main), so this batch is red for main's reasons and no member is blamed. Nothing merged; repair main first, and the members are tried again after."
    exit 1
  fi
  if [ "$br_n" -lt 2 ] || [ -n "${QUEUE_NO_HALVING:-}" ]; then
    echo "The batch run is not green; nothing merged. Fix it on $1 or drop a PR and run again."
    [ "$br_n" -ne 1 ] || { batch_suspect "$(echo $br_members)" "${br_why:-its batch of one went red}"; red_hold "$(echo $br_members)" "${br_why:-its batch of one went red}"; batch_line "$(echo $br_members)" "waits for a new push" "its batch of one went red; it goes into a later batch when a fix is pushed"; }; red_batch_main_cause
    exit 1
  fi
  # The failed test files name the member whose files they follow: it is dropped
  # at once, nobody is asked, and the rest run once as the batch (no halving).
  br_wake=$(halving_by_wake); br_inh=${QUEUE_HALF_CHAIN:-} # the halves still to run after this batch, when it is itself a half read from its note
  br_cul=$(batch_culprit "$br_members" "$(batch_failed_all "$1")")
  if [ -n "$br_cul" ]; then
    br_rest=$(printf '%s\n' $br_members | grep -vx "$br_cul" | tr '\n' ' '); br_rest=${br_rest% }
    echo "The failed tests follow the files of #$br_cul, so it is taken out; the rest, #$(printf '%s' "$br_rest" | sed 's/ / #/g'), run once as the batch."
    queue_note_post "$br_cul" "$(culprit_say "$br_cul" "$br_test" "$(red_with_say "$br_cul")")" >/dev/null 2>&1 || true
    batch_suspect "$br_cul" "${br_why:-its tests failed when tested with the others}" # proven by its files, so held whether or not the failure can be read
    batch_line "$br_cul" "dropped" "its tests failed when tested with the others${br_test:+ ($br_test)}"
    batch_line "$br_cul" "waits for a new push" "its agent is sent to fix it; it goes into a later batch when the fix is pushed"
    # A member set aside here means a green half no longer shows its sibling red (#5173): the mark goes off the chain and into a file.
    : > "$flaky_dir/half.setaside" 2>/dev/null || true; br_inh=$(printf '%s' "$br_inh" | sed 's/sib://g')
    if [ "$br_wake" = yes ]; then halving_rest_by_wake "$br_rest" "$br_inh" "$br_test"; else batch_half_run "$br_rest" || true; fi
    red_batch_main_cause
    [ "$(prove_once_on "$rules")" != yes ] || because="dropped from batch"; for pr in $br_dropped; do serial_one "$pr"; done
    if [ -z "$QUEUE_IN_DRAIN" ]; then deploy_if_due "$b_begin"; fi
    exit 0
  fi
  set -- $br_members; br_h=$(batch_halves "$@")
  br_a=$(printf '%s\n' "$br_h" | sed -n 1p); br_b=$(printf '%s\n' "$br_h" | sed -n 2p)
  echo "The batch run is not green. Finding the member by halving: running #$(printf '%s' "$br_a" | sed 's/ / #/g') first; #$(printf '%s' "$br_b" | sed 's/ / #/g') after it."
  br_rc=0; br_single=yes; case "$br_b" in *" "*) br_single=no ;; esac; rm -f "$flaky_dir/half.setaside" 2>/dev/null || true
  if [ "$br_wake" = yes ]; then halving_first_by_wake "$br_a" "$br_b" "$br_inh" "$br_test" # asked for and left for a wake; the rest is kept on its note (queue/halving.sh, #4413)
  else batch_half_run "$br_a" || br_rc=$?; fi
  if [ "$br_wake" = yes ]; then :
  elif [ "$br_rc" -eq 0 ] && [ "$br_single" = yes ] && [ ! -f "$flaky_dir/half.setaside" ]; then
    # The first half is green with every member run and the other is one pull request: it is the one (#5173: not when a member was set aside).
    queue_note_post "$br_b" "$(halving_say "$br_b" "$br_test" "$(red_with_say "$br_b")")" >/dev/null 2>&1 || true
    batch_suspect "$br_b" "${br_why:-the batch went red with it and green without it}" # proven by the comparison, so held whether or not the failure can be read
    batch_line "$br_b" "dropped" "the batch went red with it and green without it${br_test:+ ($br_test)}"
    batch_line "$br_b" "waits for a new push" "it is not landed on its pull request checks alone; they do not run the tests"
  else
    batch_half_run "$br_b" || br_rc=$?
  fi
  red_batch_main_cause
  [ "$(prove_once_on "$rules")" != yes ] || because="dropped from batch"; for pr in $br_dropped; do serial_one "$pr"; done
  if [ -z "$QUEUE_IN_DRAIN" ]; then deploy_if_due "$b_begin"; fi
  exit 0
}

# redmain_fixes ISSUE < pull requests as "NUMBER<TAB>BODY-ON-ONE-LINE": the
# open pull requests whose body closes the red-main issue ISSUE ("Closes #N",
# "Fixes #N" or "Resolves #N"), one number per line.
redmain_fixes() {
  tr -d '\r' | awk -F'\t' -v n="$1" '
    { b = tolower($0); sub(/^[^\t]*\t/, "", b)
      if (match(b, "(close[sd]?|fix(e[sd])?|resolve[sd]?)[: ]+#" n "([^0-9]|$)")) print $1 }'
}

# redmain_diff_fixes FAILED < pull requests as "NUMBER<TAB>CHANGED FILES (space
# between)": the pull requests whose diff already holds the fix for the failing
# check, one number a line. FAILED is the failed-test text of main's red run
# (failed_tests_from_log); a pull request is a fix when it changes a file whose
# path, or whose name, FAILED names. A person never writes "Closes" for it.
redmain_diff_fixes() {
  tr -d '\r' | awk -F'\t' -v f="$1" '
    { n = split($2, a, " "); for (i = 1; i <= n; i++) { p = a[i]; b = p; sub(/^.*\//, "", b)
        if (p != "" && (index(f, p) > 0 || (length(b) >= 5 && index(f, b) > 0))) { print $1; break } } }'
}

# redmain_found ISSUE CANDIDATES: the green CANDIDATES (one number a line) whose
# diff already fixes the check main's last red run failed, read from the run the
# red-main issue names, its link read from the issue's body as well as its
# comments (the opener puts it in the body; a later note adds it as a
# comment). REST only; the log is read once, and only when a candidate
# exists. One a line, or nothing. The search ending with nothing is a real
# answer, never a reason to abort: under set -e, a once-off pipe ending in
# grep with no match (exit 1) silently killed the whole drain for 45
# minutes (#2871) because the link lived only in the body and this read
# only its comments; every function below that ends a pipe the same way is
# guarded with "|| true" for the same reason.
redmain_found() {
  [ -n "$2" ] || return 0
  rf_run=$({ gh api "repos/{owner}/{repo}/issues/$1" --jq '.body' 2>/dev/null; gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[].body' 2>/dev/null; } | tr -d '\r' | grep -o '/actions/runs/[0-9]*' | grep -o '[0-9]*$' | sort -n | tail -n 1) || true
  [ -n "$rf_run" ] || return 0
  rf_failed=$(failed_tests_from_log "$(gh run view "$rf_run" --log-failed 2>/dev/null)"; gh api "repos/{owner}/{repo}/issues/$1" --jq '.body' 2>/dev/null | tr -d '\r' | sed -n '/^What main says:/,$p')
  [ -n "$rf_failed" ] || return 0
  for rf_pr in $2; do
    printf '%s\t%s\n' "$rf_pr" "$(gh api "repos/{owner}/{repo}/pulls/$rf_pr/files?per_page=100" --jq '[.[].filename] | join(" ")' 2>/dev/null | tr -d '\r')"
  done | redmain_diff_fixes "$rf_failed"
}

# redmain_pick CANDIDATES FIXES: while main is red, the one pull request the
# drain lands, first and alone: the first of CANDIDATES (the green ones, one
# a line) that is also in FIXES. Nothing when none of them is green.
redmain_pick() {
  printf '%s\n' "$1" | awk -v f=" $(printf '%s' "$2" | tr '\n' ' ') " 'index(f, " " $1 " ") > 0 { print $1; exit }'
}

# redmain_say ISSUE PICK FIXES: the line a round says while main is red:
# which pull request lands first, or that no batch is built and what the
# round waits on.
redmain_say() {
  if [ -n "$2" ] && [ -n "${4:-}" ]; then
    echo "Main is red (issue #$1); landing #$2, whose changes already fix the failing check, first and alone. No batch is built before it."
  elif [ -n "$2" ]; then
    echo "Main is red (issue #$1); landing #$2, which closes it, first and alone. No batch is built before it."
  elif [ -n "$(printf '%s' "$3" | tr -d ' \n')" ]; then
    echo "Main is red (issue #$1); no batch is built. Waiting for #$(printf '%s' "$3" | tr '\n' ' ' | sed 's/ *$//; s/ / #/g'), the pull request that closes it, to turn green."
  else
    echo "Main is red (issue #$1) and no open pull request closes it; no batch is built, so no run is spent. A pull request that fixes main, with Closes #$1 in its body, lands first."
  fi
}

# round_leftout OPEN POOL BASE TRIED: the green, mergeable pull requests aimed
# at BASE that are in OPEN but not in POOL (the round the drive named left
# them out), one a line, so the log can name each with its reason.
round_leftout() {
  drain_candidates "$1" "$3" "$4" | awk -v p="$(printf '%s\n' "$2" | cut -f1 | tr '\n' ' ')" 'index(" " p, " " $1 " ") == 0'
}

# redmain_round: the drain's look at a red main, once a round, with this round's
# OPEN, BASE, TRIED and RUSH_NOW set. While a red-main issue is open the pull request
# that closes it is picked first and alone, whatever the round named, and no batch is
# built until it has landed (redmain_landed); one look a round, on the REST budget.
# A green pull request the round left out is named with its reason, except one that
# closes the red-main issue: it is never held back for the round, so no line says it
# waits for the next round.
redmain_round() {
  rm_issue=""; rm_fixes=""
  if [ -z "${redmain_landed:-}" ] && [ -z "${main_rerun_waiting:-}" ] && [ -z "$(printf '%s' "$rush_now" | tr -d ' ')" ]; then
    rm_issue=$(main_red_issue)
    [ -z "$rm_issue" ] || rm_fixes=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | "\(.number)\t\((.body // "") | gsub("[\r\n]+"; " "))"' 2>/dev/null | redmain_fixes "$rm_issue")
  fi
  for lo in $(round_leftout "$open" "$round_pool_list" "$base" "$tried"); do
    case " $(printf '%s' "$rm_fixes" | tr '\n' ' ') " in *" $lo "*) continue ;; esac
    say "round $round: #$lo is green but not in the round the drive named, so it waits for the next round."
  done
  [ -n "$rm_issue" ] || return 0
  rm_cands=$(drain_candidates "$open" "$base" "$tried"); rm_found=""
  # No pull request closes it: a green one whose diff already holds the fix goes first, said on the issue once.
  [ -n "$(redmain_pick "$rm_cands" "$rm_fixes")" ] || rm_found=$(redmain_found "$rm_issue" "$(printf '%s\n' "$rm_cands" | cut -f1 | sed '/^$/d')")
  if [ -n "$rm_found" ]; then
    rm_fixes=$rm_found
    rm_first=$(printf '%s\n' "$rm_found" | sed -n 1p)
    gh api "repos/{owner}/{repo}/issues/$rm_issue/comments?per_page=100" --jq '.[].body' 2>/dev/null | grep -qF "Pull request #$rm_first already holds the fix" || \
      queue_note_post "$rm_issue" "Pull request #$rm_first already holds the fix for the failing check and is green, so the queue lands it first, alone, with no Closes line needed." >/dev/null 2>&1 || true
  fi
  pick=$(redmain_pick "$rm_cands" "$rm_fixes")
  say "round $round: $(redmain_say "$rm_issue" "$pick" "$rm_fixes" "$rm_found")"
  if [ -n "$pick" ]; then redmain_landed=$pick; round_pool_list=$open; fi
  return 0
}
