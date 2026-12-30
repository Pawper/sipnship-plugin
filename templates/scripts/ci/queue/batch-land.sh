#!/bin/sh
# A batch's failed run, before the batch is closed (#6126). Sourced by queue/batch.sh; functions only.
#
# One test that fails only because the machine was busy threw away a whole batch. A batch whose failure does not point
# at a member (every failed job is a test job none of the members' files reach) has its failed jobs run again once, on
# the same commit; if they pass it lands and the test is recorded as flaky, if they fail it is closed as before. A
# failure in a part a member reaches, a rule or type check, or anything that cannot be read is never tried again.

# batch_try_again: the wait after a red run, for the run that waits (batch.sh): parts that were stopped are started
# again (batch_rerun_wanted), then the one second try. Sets batch_ok; reads and counts batch.sh's own names.
batch_try_again() {
  while [ "$batch_ok" != yes ]; do
    bc_roll=$(rest_rollup_named "$(check_lines "$batch_sha" 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}")
    [ -z "${bw_line:-}" ] || break # never the line's red
    if batch_rerun_wanted "$bc_roll"; then # a stopped run, or a red part that judged nothing (#3635)
      batch_cancel_tries=$((batch_cancel_tries + 1))
      run=$(latest_run "$branch"); run_id=${run%%	*}
      [ -n "$run_id" ] && gh_write run rerun "$run_id" --failed >/dev/null 2>&1 || break
      echo "A part of the batch's checks was stopped or could not judge the change, with nothing wrong found (try $batch_cancel_tries of ${QUEUE_CANCEL_RETRIES:-2}); re-ran them and waiting again."
    else
      batch_second_try "$batch_pr" "$branch" "$(printf '%s' "$carried" | cut -f1)" || break
    fi
    sleep 30
    if batch_again_wait; then batch_ok=yes; else batch_time_up_leave || true; fi # time up here too: left open (#3997)
  done
}

# second_try_choice FAILED FILES RULES: "yes" when no failed job points at a member, else "no". FAILED is one failed
# job a line, "name<TAB>failed step<TAB>id", without the summary job; FILES the members' files; RULES classes.txt.
# A job points at a member unless it is a test job ("tests (PART)", "tests-linux (PART)" or "app") that failed in a
# test step and that the members' files do not reach. The plugin suite's jobs share their blocks out, so a change that
# reaches one of them reaches them all. A file no class names reaches everything. Pure.
second_try_choice() {
  [ -n "$1" ] && [ -n "$2" ] || { echo no; return 0; }
  stc_cls=$(classify_paths "$2" "$3")
  case " $stc_cls " in *" other "*) echo no; return 0 ;; esac
  if printf '%s\n' "$2" | grep -qE '^packages/(web|core)/'; then stc_cls="$stc_cls own-web"; fi
  stc_mine=$(class_parts "$stc_cls" "$3")
  stc_all=$(class_parts all "$3")
  printf '%s\n' "$1" | tr -d '\r' | STC_MINE="$stc_mine" STC_ALL="$stc_all" STC_CLS=" $stc_cls " awk -F'\t' '
    BEGIN {
      n = split(ENVIRON["STC_ALL"], l, "\n"); for (i = 1; i <= n; i++) { t = index(l[i], "\t"); if (t) all[substr(l[i], 1, t - 1)] = substr(l[i], t + 1) }
      n = split(ENVIRON["STC_MINE"], l, "\n"); for (i = 1; i <= n; i++) { t = index(l[i], "\t"); if (!t) continue; mine[substr(l[i], 1, t - 1)] = 1; if (index(substr(l[i], t + 1), "tests/run.sh")) suite = 1 }
      cls = ENVIRON["STC_CLS"]
    }
    NF == 0 { next }
    {
      seen = 1
      if (tolower($2) !~ /test| part$/) { bad = 1; next }
      if ($1 == "app") { if (cls ~ / (app|core|deps|tests) /) bad = 1; next }
      if ($1 !~ /^tests(-linux)? \(.*\)$/) { bad = 1; next }
      p = $1; sub(/^tests(-linux)? \(/, "", p); sub(/\)$/, "", p)
      if (!(p in all)) bad = 1
      else if (index(all[p], "tests/run.sh")) { if (suite) bad = 1 }
      else if (p in mine) bad = 1
    }
    END { print (seen && !bad) ? "yes" : "no" }'
}

# second_try_note NAMES URL TESTS: what is said on a batch whose failed jobs are run again, with the hidden mark and
# one "Second try test:" line a failed test, read back when the batch lands.
second_try_note() {
  printf '<!-- merge-queue:second-try %s -->\n' "$2"
  printf 'The checks failed only in %s, which none of the changes in this batch reach, so the queue is running the failed jobs once more on the same commit. If they pass the batch lands; if they fail again it is closed.\n\nFirst run: %s/attempts/1\n' "$1" "$2"
  printf '%s\n' "$3" | sed -n 's/^..*$/Second try test: &/p'
}

# batch_member_files MEMBERS: the files the members' pull requests change (old names too), one a line; 1 when one cannot be read.
batch_member_files() {
  bmf_all=""
  for bmf_m in $1; do
    bmf_f=$(gh api "repos/{owner}/{repo}/pulls/$bmf_m/files?per_page=100" --paginate --jq '.[] | .filename, (.previous_filename // empty)' 2>/dev/null | tr -d '\r') && [ -n "$bmf_f" ] || return 1
    bmf_all="$bmf_all$bmf_f
"
  done
  printf '%s' "$bmf_all"
}

# batch_line_jobs HISTORY: the failed jobs of the parts the line ran for a head, in second_try_choice's words: one
# "name<TAB>failed step<TAB>id" a line, the name as GitHub's own runs write it ("app", else "tests (PART)"). The line runs
# a part as one step, so the step is read from the run's own words: "Part NAME ended with exit code 1: a test failed"
# with a failed test named; empty for anything else, which closes the batch. A failed part with no run or no
# failed job to read is a line "unread" with no step, which second_try_choice never accepts (#6137).
batch_line_jobs() {
  printf '%s\n' "$1" | awk -F'\t' '$1 ~ /^CI part: / && !($1 in s) { s[$1] = 1; if ($2 == "failure") { u = $4; sub(/.*\/runs\//, "", u); sub(/[^0-9].*/, "", u); print substr($1, 10) "\t" u } }' | while IFS='	' read -r blj_part blj_run; do
    blj_ids=""
    [ -z "$blj_run" ] || blj_ids=$(gh api "repos/{owner}/{repo}/actions/runs/$blj_run/jobs?per_page=100" --jq '.jobs[] | select(.conclusion == "failure" or .conclusion == "timed_out") | .id' 2>/dev/null | tr -d '\r')
    [ -n "$blj_ids" ] || { printf 'unread\t\t0\n'; continue; }
    blj_name="tests ($blj_part)"; [ "$blj_part" != app ] || blj_name=app
    for blj_id in $blj_ids; do
      blj_log=$(gh api "repos/{owner}/{repo}/actions/jobs/$blj_id/logs" 2>/dev/null | tr -d '\r' | sed 's/^[0-9-]*T[0-9:.]*Z //')
      blj_step=""
      if printf '%s\n' "$blj_log" | grep -q "^Part $blj_part ended with exit code 1: a test failed" && [ -n "$(failed_tests_from_log "$blj_log")" ]; then blj_step="the $blj_part part"; fi
      printf '%s\t%s\t%s\n' "$blj_name" "$blj_step" "$blj_id"
    done
  done
}

# batch_second_try BP BRANCH MEMBERS: run the failed jobs of batch BP's run again, once: only its first attempt, and
# only when second_try_choice says so. 0 when they were started; 1 otherwise, and the batch is closed as before.
batch_second_try() {
  [ "${QUEUE_SECOND_TRY:-on}" != off ] || return 1
  bst_run=$(latest_run "$2"); bst_id=${bst_run%%	*}
  [ -n "$bst_id" ] || return 1
  bst_got=$(gh api "repos/{owner}/{repo}/actions/runs/$bst_id" --jq '"\(.run_attempt) \(.html_url)"' 2>/dev/null | tr -d '\r') || return 1
  case "$bst_got" in "1 "*) ;; *) return 1 ;; esac
  bst_jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$bst_id/jobs?per_page=100" --jq '.jobs[] | ([.steps[]? | select(.conclusion == "failure") | .name][0] // "") as $s | select(.conclusion == "failure" or .conclusion == "timed_out" or (.conclusion == "cancelled" and $s != "")) | [.name, $s, (.id | tostring)] | @tsv' 2>/dev/null | tr -d '\r' | awk -F'\t' -v sum="${QUEUE_SUMMARY_CHECK:-CI passed}" '$1 != sum') || return 1
  bst_files=$(batch_member_files "$3") || return 1
  [ "$(second_try_choice "$bst_jobs" "$bst_files" "$rules")" = yes ] || return 1
  # The failed tests are read before the jobs run again, from the logs of this attempt.
  bst_tests=$(printf '%s\n' "$bst_jobs" | cut -f3 | while read -r bst_j; do
    failed_tests_from_log "$(gh api "repos/{owner}/{repo}/actions/jobs/$bst_j/logs" 2>/dev/null | sed 's/^[0-9-]*T[0-9:.]*Z //')"
  done | head -n 5)
  gh_write run rerun "$bst_id" --failed >/dev/null 2>&1 || return 1
  bst_names=$(printf '%s\n' "$bst_jobs" | cut -f1 | paste -sd, - | sed 's/,/, /g')
  queue_note_post "$1" "$(second_try_note "$bst_names" "${bst_got#* }" "$bst_tests")" >/dev/null 2>&1 || true
  echo "Batch #$1 failed only in $bst_names, which none of its changes reach; its failed jobs are running once more."
}

# batch_second_note BP: the second try's note on batch BP, or nothing.
batch_second_note() {
  gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '[.[] | select(.body | contains("<!-- merge-queue:second-try "))][0].body // ""' 2>/dev/null | tr -d '\r'
}

# batch_second_said BP: the words a closing note adds when a second try was made, naming both runs; else nothing.
batch_second_said() {
  bss_note=$(batch_second_note "$1")
  bss_url=$(printf '%s\n' "$bss_note" | sed -n 's/^<!-- merge-queue:second-try \(.*\) -->$/\1/p' | head -n 1)
  [ -n "$bss_url" ] || return 0
  case "$bss_note" in
    *"<!-- merge-queue:line-again "*) # the line sends the parts again as new runs, not a second attempt of one
      bss_sha=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.sha 2>/dev/null | tr -d '\r')
      bss_two=$(line_red_runs "$(line_history "$bss_sha")" | head -n 1)
      if [ -n "$bss_two" ] && [ "$bss_two" != "$bss_url" ]; then printf ' The failed parts were run once more first, and failed again: first run %s, second run %s.' "$bss_url" "$bss_two"
      else printf ' The failed parts were to be run once more, and no second result came in time: first run %s.' "$bss_url"; fi ;;
    *) printf ' The failed jobs were given a second try first, because no change in the batch reaches them, and failed again: first run %s/attempts/1, second try %s/attempts/2.' "$bss_url" "$bss_url" ;;
  esac
}

# batch_flake_record BP: batch BP landed. When that was on a second try, record each test that failed and then passed
# with nothing changed: "Flaky test:" lines on the batch, under the label flaky-audit.sh reads. Never fails.
batch_flake_record() {
  bfr_note=$(batch_second_note "$1")
  [ -n "$bfr_note" ] || return 0
  bfr_tests=$(printf '%s\n' "$bfr_note" | sed -n 's/^Second try test: /Flaky test: /p')
  queue_note_post "$1" "Flake: the failed jobs passed on a second try of the same commit, so nothing was wrong with any change.
${bfr_tests:-Flaky test: not named, since the red run kept no failed test name}" >/dev/null 2>&1 || true
  gh_write api -X POST "repos/{owner}/{repo}/issues/$1/labels" -f "labels[]=flaky-test" >/dev/null 2>&1 || true
}

# batch_open_refused ERRFILE: success when GitHub's answer to opening the batch's pull request says the token may not
# open pull requests (the repository's "Allow GitHub Actions to create and approve pull requests" is off, #6971).
batch_open_refused() {
  case "$(tr -d '\r' < "$1" 2>/dev/null)" in
    *"not permitted to create or approve pull requests"*|*"Resource not accessible by integration"*) return 0 ;;
  esac
  return 1
}

# batch_refused_land: the batch's pull request could not be opened (batch_open_refused), so the members land one at a
# time, and one line says why. The pushed batch branch stays; nothing is deleted.
batch_refused_land() {
  echo "The batch pull request could not be opened with the workflow's own token, because this repository does not let Actions open pull requests; landing the changes one at a time instead."
  : > "$flaky_dir/batch.state" 2>/dev/null || true
  because="batch pull request not allowed"
  for pr in $(printf '%s' "$carried" | cut -f1) $dropped; do serial_one "$pr"; done
}
