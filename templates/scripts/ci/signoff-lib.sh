#!/bin/sh
# The last sign-off step ("CI passed") never stands behind a test. Where a project's own ci.yml asks for it in its
# sign-off job (the ci.yml the plugin ships does not), that job asks for a place of its own, a runner carrying only
# the marks named in its runs-on line, while the repository variable CI_SIGNOFF_RUNNER is on; otherwise any machine,
# as before. The marks are read from that one line, so the switch, the place and the job never disagree. Where the
# project is connected, SipNShip's service keeps the switch; the queue keeps it too where its token may write
# variables, and the queue's look starts again a sign-off left waiting for a place that has gone.

# signoff_marks [CI_YML]: the marks the sign-off job asks for while the switch is on, comma-separated, read from its
# runs-on line; nothing when the workflow names no place, which is every project without one.
signoff_marks() {
  sed -n "s/.*vars\.CI_SIGNOFF_RUNNER == 'on' && '\[\([^]]*\)\]'.*/\1/p" "${1:-.github/workflows/ci.yml}" 2>/dev/null | head -n 1 | tr -d '" \r'
}

# signoff_carrying RUNNERS MARKS [STATUS]: the runners (one "id<TAB>name<TAB>status<TAB>labels" a line) that carry
# every mark, online ones only when STATUS is "online"; none when there are no marks.
signoff_carrying() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v m="$2" -v st="${3:-}" '
    BEGIN { n = split(m, mk, ",") }
    NF == 0 || n == 0 || (st != "" && $3 != st) { next }
    { ok = 1; for (i = 1; i <= n; i++) if (index("," $4 ",", "," mk[i] ",") == 0) ok = 0; if (ok) print }'
}

# signoff_runner_var RUNNERS CURRENT MARKS: what to set CI_SIGNOFF_RUNNER to, or nothing when it already says so.
# "on" only while an online runner carries every mark, so the step never waits for a machine nobody has; "off"
# otherwise, and unset counts as off.
signoff_runner_var() {
  sv=off; [ -z "$(signoff_carrying "$1" "$3" online)" ] || sv=on
  [ "$sv" = "${2:-off}" ] || echo "$sv"
}

# signoff_build_runners RUNNERS MARKS: the runners (one "id<TAB>name<TAB>status<TAB>labels..." a line) that are build
# machines: every one but the place. The one filter for every place machines are counted or listed: the queue's
# machines online, idle and kept (build_runners in batch-lib.sh), the nightly audit, and the two machine helpers
# (runner-watch.sh, runner-doctor.sh). The place is idle nearly always, so counted it would read as a free machine
# while tests wait, and as one online when every build machine is off. Where a job's labels are matched against the
# machines (queue/rescue.sh), the whole list is read instead, so a sign-off waiting for its busy place is never
# read as asking for a machine nobody has. Every runner where the workflow names no place.
signoff_build_runners() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v m="$2" '
    BEGIN { n = split(m, mk, ",") }
    NF == 0 || index("," $4 ",", ",landing,") || index("," $4 ",", ",linux-landing,") { next }
    { ok = n > 0; for (i = 1; i <= n; i++) if (index("," $4 ",", "," mk[i] ",") == 0) ok = 0; if (!ok) print }'
}

# landing_runner_keep OK RUNNERS: the queue's own place (a runner carrying only the mark "landing", added by
# add-runner.ps1). Sets CI_LANDING_RUNNER "on" while such a runner is online and "off" as soon as none is, so the
# queue's run never asks for a place that has gone, where queue-drain.yml names the setting. A failed read (OK not
# yes) leaves it as it was; a refused write is said once. A run already waiting for a place that went is wake.sh's to
# start again. The place is never counted as a build machine (signoff_build_runners above). Ends 0.
# The Linux place (the mark "linux-landing", added by add-linux-runner.sh) is kept the same way in CI_LINUX_LANDING.
landing_runner_keep() {
  [ "$1" = yes ] || return 0
  landing_place_keep CI_LANDING_RUNNER landing "the landing place" "$2"
  landing_place_keep CI_LINUX_LANDING linux-landing "the Linux landing place" "$2"
}

# landing_place_keep VARIABLE MARK WORDS RUNNERS: one place's setting, where queue-drain.yml names it. Ends 0.
landing_place_keep() {
  grep -q "vars\.$1 " .github/workflows/queue-drain.yml 2>/dev/null || return 0
  lk_cur=$(gh_write api "repos/{owner}/{repo}/actions/variables/$1" --jq .value 2>/dev/null | tr -d '\r' || true)
  lk_set=$(signoff_runner_var "$4" "$lk_cur" "$2")
  [ -n "$lk_set" ] || return 0
  if set_repo_var "$1" "$lk_set"; then say "runners: $3 is $lk_set."
  elif [ "${lk_refused:-}" != "$1=$lk_set" ]; then lk_refused="$1=$lk_set"; say "runners: $3 should be $lk_set; the queue may not set it."; fi
  return 0
}

# signoff_other_jobs JOBS MARKS: the jobs (one "run<TAB>attempt<TAB>name<TAB>status<TAB>labels..." a line) less a
# sign-off asking for the place. The stuck-build rescue (queue/rescue.sh) reads them, so a sign-off waiting for a
# place that has gone is left to signoff_rescue, which starts that one job again, never the whole run.
signoff_other_jobs() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v m="$2" '
    BEGIN { n = split(m, mk, ",") }
    NF == 0 { next }
    { ok = n > 0 && $3 == "CI passed"; for (i = 1; i <= n; i++) if (index("," $5 ",", "," mk[i] ",") == 0) ok = 0; if (!ok) print }'
}

# signoff_runner_keep OK RUNNERS: sets CI_SIGNOFF_RUNNER from the runners read (runner_labels_keep in queue/runs.sh
# calls it at every drain round and ten-minute look, before anything else, so an empty list still turns it off),
# where ci.yml names a place. A failed read (OK not yes) leaves it as it was; a refused write is said once, not every
# round. Then a sign-off left waiting for a place that has gone is started again (signoff_rescue). Always ends 0.
signoff_runner_keep() {
  landing_runner_keep "$1" "$2" # the queue's own place, kept from the same read, with or without a sign-off place
  sk_marks=$(signoff_marks)
  [ "$1" = yes ] && [ -n "$sk_marks" ] || return 0
  sk_cur=$(signoff_switch_now)
  sk_set=$(signoff_runner_var "$2" "$sk_cur" "$sk_marks")
  [ "$sk_cur" != on ] || signoff_seen_mark
  if [ -n "$sk_set" ]; then
    if set_repo_var CI_SIGNOFF_RUNNER "$sk_set"; then
      say "runners: the sign-off place is $sk_set."; sk_cur=$sk_set; sk_refused=""
    else
      [ "${sk_refused:-}" = "$sk_set" ] || say "runners: the sign-off place should be $sk_set; the queue may not set it, so SipNShip's service keeps it where the project is connected."
      sk_refused=$sk_set
    fi
  fi
  signoff_rescue "$2" "$sk_marks" "$sk_cur"
  return 0
}

# signoff_switch_now: the switch as GitHub holds it now, nothing when unset or unread (which counts as off).
signoff_switch_now() { gh_write api "repos/{owner}/{repo}/actions/variables/CI_SIGNOFF_RUNNER" --jq .value 2>/dev/null | tr -d '\r' || true; }

# Where the queue remembers, across its runs, when it last saw the switch on: a sign-off queued then may still wait.
signoff_seen_file() { printf '%s' "${SIGNOFF_SEEN_FILE:-${HOME:-.}/.sipnship/queue/signoff-on}"; }
signoff_seen_mark() { mkdir -p "$(dirname "$(signoff_seen_file)")" 2>/dev/null && date +%s > "$(signoff_seen_file)" 2>/dev/null; return 0; }
signoff_seen_lately() {
  ss_at=$(cat "$(signoff_seen_file)" 2>/dev/null | tr -dc '0-9')
  [ -n "$ss_at" ] && [ $(( $(date +%s) - ss_at )) -lt 86400 ] && echo yes || echo no
}

# signoff_stranded_act JOBS MARKS RUN_STATUS: what to do for one run of ci.yml, from its latest attempt's jobs (one
# "id<TAB>name<TAB>status<TAB>conclusion<TAB>labels<TAB>runner" a line). "cancel" while its sign-off waits for the
# place (queued, asking for every mark) and every other job has ended, so no test is ever stopped; "rerun JOB" once
# the run has ended and its sign-off was stopped before any machine took it while every other job ran to its end:
# a run whose other jobs were stopped too was ended on purpose, and is left alone. Nothing otherwise. Pure.
signoff_stranded_act() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v m="$2" -v rs="$3" '
    BEGIN { n = split(m, mk, ",") }
    NF == 0 || n == 0 { next }
    $2 == "CI passed" { ok = 1; for (i = 1; i <= n; i++) if (index("," $5 ",", "," mk[i] ",") == 0) ok = 0
      if (ok) { id = $1; st = $3; con = $4; who = $6 }; next }
    $3 != "completed" { open = 1 }
    $4 == "cancelled" { other = 1 }
    END {
      if (id == "" || open) exit
      if (rs != "completed" && (st == "queued" || st == "waiting")) print "cancel"
      else if (rs == "completed" && st == "completed" && con == "cancelled" && who == "" && !other) print "rerun " id
    }'
}

# signoff_restart RUN [CURRENT [RUNNERS]]: for a run whose sign-off was stopped before any machine took it
# (signoff_stranded_act says "rerun JOB"), starts that one job again and returns 0: the queue then waits for that job,
# never reads the stop as a failure, and never runs every test part again. With the switch off the job takes an
# ordinary machine; with it on, it takes the place, so it is started while the place is online (or the runners cannot
# be read) and left for a later look, still returning 0, only while the place is known offline: the switch goes off
# within minutes, and the job would ask for the place once more. A refused start returns 1, as do a run paused for a
# rushed change (its pause kept as a ref, queue/rush-levels.sh) and any other run, and the queue handles them as
# before: it runs the whole run again. CURRENT is the switch, and RUNNERS the runner list, when the caller has just
# read them.
signoff_restart() {
  st_marks=$(signoff_marks); [ -n "$st_marks" ] || return 1
  st_jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$1/jobs?filter=latest&per_page=100" \
    --jq '.jobs[] | [.id, .name, .status, (.conclusion // ""), (.labels | join(",")), (.runner_name // "")] | @tsv' 2>/dev/null) || return 1
  st_act=$(signoff_stranded_act "$st_jobs" "$st_marks" completed)
  case "$st_act" in rerun\ *) : ;; *) return 1 ;; esac
  if gh api "repos/{owner}/{repo}/git/matching-refs/queue/paused-" --jq '.[].ref' 2>/dev/null | tr -d '\r' | grep -q "^refs/queue/paused-[0-9]*-$1-"; then return 1; fi
  if [ $# -ge 2 ]; then st_cur=$2; else st_cur=$(signoff_switch_now); fi
  if [ "$st_cur" = on ]; then
    if [ $# -ge 3 ]; then st_run=$3; else st_run=$(GH_TOKEN="${ADMIN_TOKEN:-${GH_TOKEN:-}}" gh api 'repos/{owner}/{repo}/actions/runners?per_page=100' --jq '.runners[] | [.id, .name, .status, ([.labels[].name] | join(","))] | @tsv' 2>/dev/null) || st_run=unread; fi
    [ "$st_run" = unread ] || [ -n "$(signoff_carrying "$st_run" "$st_marks" online)" ] || return 0
  fi
  gh api -X POST "repos/{owner}/{repo}/actions/jobs/${st_act#rerun }/rerun" >/dev/null 2>&1 || return 1
  say "runners: a stopped sign-off started again on its own, never the whole run."
  return 0
}

# signoff_rescue RUNNERS MARKS CURRENT: while no online runner carries the marks, a sign-off queued for the place
# would wait for ever, since a job keeps the machine it asked for when it was queued. So its run is stopped and, in
# the same step, once the run has ended (about thirty seconds at most) and the switch is off, that one job is started
# again (signoff_restart), which takes an ordinary machine; a run not yet ended is started at the next look, or by
# the queue's own wait on it. Only a run of an open pull request, at its head, is touched. Looked at only when the
# place could have been asked for (the switch is on, a runner carries the marks, or the switch was seen on in the
# last day), and at most every ten minutes in one drain. It acts before the stuck-build rescue, which never reads a
# sign-off waiting for the place (signoff_other_jobs). The workflow's own token may stop and start runs. Ends 0.
signoff_rescue() {
  [ -n "$2" ] && [ -z "$(signoff_carrying "$1" "$2" online)" ] || return 0
  [ "$3" = on ] || [ -n "$(signoff_carrying "$1" "$2")" ] || [ "$(signoff_seen_lately)" = yes ] || return 0
  sr_now=$(date +%s); [ $((sr_now - ${sr_last:-0})) -ge 600 ] || return 0
  sr_last=$sr_now; sr_tab=$(printf '\t')
  sr_runs=$(gh api "repos/{owner}/{repo}/actions/workflows/ci.yml/runs?event=pull_request&per_page=20" \
    --jq '.workflow_runs[] | [.id, .status, (.conclusion // "none"), .head_branch, .head_sha] | @tsv' 2>/dev/null | tr -d '\r') || return 0
  sr_open=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [.head.ref, .head.sha] | @tsv' 2>/dev/null | tr -d '\r') || return 0
  printf '%s\n' "$sr_runs" | while IFS="$sr_tab" read -r sr_id sr_st sr_con sr_ref sr_sha; do
    [ -n "$sr_id" ] || continue
    [ "$sr_st" != completed ] || [ "$sr_con" = cancelled ] || continue
    printf '%s\n' "$sr_open" | grep -qxF "$sr_ref$sr_tab$sr_sha" || continue
    sr_jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$sr_id/jobs?filter=latest&per_page=100" \
      --jq '.jobs[] | [.id, .name, .status, (.conclusion // ""), (.labels | join(",")), (.runner_name // "")] | @tsv' 2>/dev/null) || continue
    case "$(signoff_stranded_act "$sr_jobs" "$2" "$sr_st")" in
      cancel)
        gh api -X POST "repos/{owner}/{repo}/actions/runs/$sr_id/force-cancel" >/dev/null 2>&1 || continue
        say "runners: a sign-off on $sr_ref waited for a place that has gone; stopped, to start again on an ordinary machine."
        sr_try=0 # bounded: the run ends within seconds of a forced stop
        while [ "$sr_try" -lt "${SIGNOFF_RESTART_TRIES:-6}" ]; do
          sr_try=$((sr_try + 1))
          [ "$(gh api "repos/{owner}/{repo}/actions/runs/$sr_id" --jq .status 2>/dev/null | tr -d '\r')" != completed ] || break
          sleep "${SIGNOFF_RESTART_SECONDS:-5}"
        done
        signoff_restart "$sr_id" "$3" "$1" || true ;;
      rerun\ *) signoff_restart "$sr_id" "$3" "$1" || true ;;
    esac
  done || true
  return 0
}

# signoff_lag JOBS: the seconds from the last other job's end to the sign-off's end, or nothing when it cannot be
# told. JOBS is "name<TAB>completed<TAB>conclusion" a line, completed in epoch seconds, empty while a job is not
# over. The sign-off is the job named "CI passed", counted only when it ran (passed or failed): one cancelled while
# it waited ends when it was cancelled, which says nothing about the wait.
signoff_lag() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $2 == "" || $2 + 0 == 0 { next }
    $1 == "CI passed" { if (NF < 3 || $3 == "success" || $3 == "failure") s = $2 + 0; next }
    $2 + 0 > m { m = $2 + 0 }
    END { if (s > 0 && m > 0) print s - m }'
}

# signoff_slow_runs RUNS LIMIT: the runs (one "run<TAB>lag" a line) whose lag is over LIMIT seconds.
signoff_slow_runs() {
  printf '%s\n' "$1" | awk -F'\t' -v lim="${2:-60}" 'NF >= 2 && $2 != "" && $2 + 0 > lim + 0'
}

# signoff_slow_line SLOW: the audit's line for the runs signoff_slow_runs found, in plain words, nothing when there
# are none.
signoff_slow_line() {
  [ -n "$1" ] || return 0
  n=$(printf '%s\n' "$1" | grep -c .)
  worst=$(printf '%s\n' "$1" | awk -F'\t' '$2 + 0 > w { w = $2 + 0 } END { print w + 0 }')
  printf 'In %s recent run(s) the final check of a change waited more than a minute for a machine after its tests ended, the longest %s seconds. It has a machine of its own, which may be offline or busy.' "$n" "$worst"
}

# signoff_unkept_line RUNNERS MARKS SWITCH: the audit's line when the switch CI_SIGNOFF_RUNNER disagrees with the
# machines (on with no place online, or off with one online) for a project that names a place; the service keeps it
# within five minutes of any change, so a mismatch seen at night means it could not write the setting. Plain words,
# nothing when they agree or the workflow names no place. RUNNERS is "id<TAB>name<TAB>status<TAB>labels" a line.
signoff_unkept_line() {
  [ -n "$2" ] || return 0
  [ -n "$(signoff_runner_var "$1" "${3:-off}" "$2")" ] || return 0
  printf 'The sign-off setting does not match the machines, and the app could not change it: it has no permission to change repository variables. The app'"'"'s owner turns on "Variables: read and write" in the app'"'"'s own settings, and the project accepts it on the installation page.'
}

# signoff_stretch ROWS [LIMIT]: the time between a head's last part passing and "CI passed" being written, when it is
# over LIMIT seconds (120), as "SECONDS<TAB>cause"; nothing otherwise, or when it cannot be told (#4869). ROWS is
# "status<TAB>context<TAB>state<TAB>epoch<TAB>description" and "run<TAB>name<TAB>conclusion<TAB>ended<TAB>started" a line.
# A part counts from the first time it passed, so checks run again later never hide the wait. Where the line writes
# "CI passed" as a status, that is the word; a check run of the same name may only have handed over to it. Pure.
signoff_stretch() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v lim="${2:-120}" '
    function part(n, t) { if (n != "signoff" && t > 0 && (!(n in first) || t < first[n])) first[n] = t }
    $1 == "status" && $2 == "CI passed" { said = 1; if (index($5, "Waiting for SipNShip")) handed = 1
      if ($3 == "success" && (!s || $4 + 0 < s)) { s = $4 + 0; words = $5 }; next }
    $1 == "status" && index($2, "CI part: ") == 1 { if ($3 == "success") part(substr($2, 10), $4 + 0); next }
    $1 == "run" && $3 == "success" && $2 == "CI passed" { if (!r || $4 + 0 < r) { r = $4 + 0; rs = $5 + 0 }; next }
    $1 == "run" && $3 == "success" && ($2 == "checks" || $2 ~ /^tests[^(]*\(.*\)$/) { n = $2; sub(/^[^(]*\(/, "", n); sub(/\)$/, "", n); part(n, $4 + 0) }
    END {
      for (n in first) if (first[n] > last) last = first[n]
      at = said ? s : r
      if (!at || !last || at - last <= lim) exit
      if (said && handed && words == "Every check that ran is green.") why = "SipNShip\047s line never wrote it, and it came only when the checks were run again"
      else if (said) why = "SipNShip\047s line wrote it late"
      else if (rs - last > lim) why = "its final step waited for a machine"
      else why = "its final step ran long"
      print at - last "\t" why
    }'
}

# signoff_stretch_say SHA BATCH: says signoff_stretch for batch BATCH, whose head is SHA, in the queue's log. A read
# that fails says nothing. Also kept for Cost as "SECONDS<TAB>cause code" in passed-late.tsv under the queue's folder,
# emptied first, so a batch with no late one leaves none behind (#5295). Always ends 0.
signoff_stretch_say() {
  [ -z "${flaky_dir:-}" ] || : > "$flaky_dir/passed-late.tsv" 2>/dev/null || true
  [ -n "${1:-}" ] || return 0
  ss_rows=$({ gh api "repos/{owner}/{repo}/commits/$1/statuses?per_page=100" --jq '.[] | ["status", .context, .state, (.created_at | fromdate), (.description // "")] | @tsv'
    gh api "repos/{owner}/{repo}/commits/$1/check-runs?per_page=100" --jq '.check_runs[] | ["run", .name, (.conclusion // ""), ((.completed_at // "") | if . == "" then "" else fromdate end), ((.started_at // "") | if . == "" then "" else fromdate end)] | @tsv'; } 2>/dev/null) || return 0
  ss_got=$(signoff_stretch "$ss_rows")
  [ -n "$ss_got" ] || return 0
  ss_s=${ss_got%%	*}
  case "$ss_got" in *"never wrote"*) ss_code=unwritten ;; *"wrote it late"*) ss_code=late ;; *"a machine"*) ss_code=machine ;; *) ss_code=slow ;; esac
  [ -z "${flaky_dir:-}" ] || printf '%s\t%s\n' "$ss_s" "$ss_code" > "$flaky_dir/passed-late.tsv" 2>/dev/null || true
  say "batch #$2: \"CI passed\" was written $((ss_s / 60))m $((ss_s % 60))s after its last part passed: ${ss_got#*	}."
  return 0
}
