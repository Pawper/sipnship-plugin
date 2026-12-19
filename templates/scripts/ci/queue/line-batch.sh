#!/bin/sh
# A batch's checks under the line for runners (spec 009, "The line for
# runners"). Sourced by scripts/ci/queue/rescue.sh; functions only.
#
# While SipNShip keeps the order of the checks, a batch's own run starts
# nothing heavy: its "classify" and "checks" jobs are skipped by the switch
# and its "CI passed" job fails, saying nothing was proven. The batch is
# then in SipNShip's line like a change, ahead of every ordinary change, and
# the run the line starts for it reports "CI passed" on the batch's head as a
# commit status. So when the batch's own run ended that way, the queue waits
# for that status instead of reading the skipped run as a failed batch.
#
# Only a run for the pull request itself is read so: a run the queue started
# by dispatch (a project with no queue App) skips those two jobs by design,
# whatever the switch says, and its red is the batch's own red. With the
# switch off a pull request's run never skips them (ci.yml's own condition),
# so a red batch costs one read of its run and nothing else changes.

command -v gh_write >/dev/null 2>&1 || gh_write() { GH_TOKEN="${QUEUE_MERGE_TOKEN:-${GH_TOKEN:-}}" gh "$@"; }

# line_left_jobs JOBS: "yes" when a run's "classify" or "checks" job was
# skipped (the switch was on when it started), so the line runs its checks.
# JOBS is one "NAME<TAB>STATUS<TAB>CONCLUSION ..." a line. Pure.
line_left_jobs() {
  if printf '%s\n' "${1:-}" | tr -d '\r' | awk -F'\t' '($1 == "classify" || $1 == "checks") && $3 == "skipped" { f = 1 } END { exit !f }'; then
    echo yes
  else
    echo no
  fi
}

# line_status_word STATES: the line's word on a head from its "CI passed"
# commit statuses, newest first, one "STATE<TAB>DESCRIPTION" a line (the
# description may be left out): "green" on success; "red" on a failure whose
# description begins "Failed:", a check that really failed (the dispatched
# run's own words); "refused" on any other failure ("Never ran", "Did not
# finish", "Could not be run in a run like this", "Needs what a dispatched run
# cannot do", or no words), which proves nothing about the change; "pending" while its run goes on or ended with no
# verdict (an error: the line starts it again); "none" with no status yet. Pure.
line_status_word() {
  lsw_first=$(printf '%s\n' "${1:-}" | tr -d '\r' | awk 'NF { print; exit }')
  lsw_state=${lsw_first%%	*}
  lsw_desc=""; [ "$lsw_state" = "$lsw_first" ] || lsw_desc=${lsw_first#*	}
  case "$lsw_state" in
    success) echo green ;;
    failure) case "$lsw_desc" in "Failed:"*) echo red ;; *) echo refused ;; esac ;;
    pending|error) echo pending ;;
    *) echo none ;;
  esac
}

# line_failed_parts STATES [names]: the parts that failed on the line, from a head's commit statuses ("CONTEXT<TAB>STATE<TAB>DESCRIPTION",
# newest first, as line_statuses reads them): each "CI part: NAME" whose newest word is a failure, with its own words after it
# in brackets when it gives the test (leave them off with "names"); when no part is named, what the line's "CI passed" said
# failed ("Failed: shell-7. Never ran: ..." gives shell-7). A part still waiting or running is never named. Pure (#4846).
line_failed_parts() {
  printf '%s\n' "${1:-}" | tr -d '\r' | awk -F'\t' -v names="${2:-}" '
    NF >= 2 && !($1 in seen) { seen[$1] = 1
      if ($1 ~ /^CI part: / && $2 ~ /^(failure|error)$/) { out = out (out == "" ? "" : ", ") substr($1, 10) detail($3) }
      if ($1 ~ /^CI part: / && $3 ~ /^Failed:/) pd[substr($1, 10)] = $3
      if ($1 == "CI passed" && $2 == "failure" && $3 ~ /^Failed:/) { sum = $3; sub(/^Failed: */, "", sum); sub(/\. .*/, "", sum); sub(/\.$/, "", sum) } }
    function detail(t,  d) { d = t; sub(/^Failed: */, "", d); return (names == "" && t ~ /^Failed/ && d != "") ? " (" d ")" : "" }
    END { if (sum != "") { n = split(sum, w, " "); r = ""
            for (i = 1; i <= n; i++) r = r (r == "" ? "" : ", ") w[i] (w[i] in pd ? detail(pd[w[i]]) : "")
            print r } else print out }'
}
# line_unrun_count STATES: how many parts the line stopped before they ran, from the "CI passed" summary's "Never ran: ..." list. Pure.
line_unrun_count() {
  printf '%s\n' "${1:-}" | tr -d '\r' | awk -F'\t' '$1 == "CI passed" && !done { done = 1; if ($3 ~ /Never ran: /) { t = $3; sub(/.*Never ran: */, "", t); sub(/\.( .*)?$/, "", t); n = split(t, w, " ") } }
    END { print n + 0 }'
}
# line_failed_why STATES: the reason a red batch is recorded with when its run's own log says none: "job NAME" for the failed parts.
line_failed_why() { lfw_n=$(line_failed_parts "${1:-}" names); [ -z "$lfw_n" ] || printf 'job %s\n' "$lfw_n"; }
# line_statuses SHA: the commit statuses of a head, newest first, "CONTEXT<TAB>STATE<TAB>DESCRIPTION" a line; nothing when unread.
line_statuses() { gh api "repos/{owner}/{repo}/commits/$1/statuses?per_page=100" --jq '.[] | [.context, .state, (.description // "")] | @tsv' 2>/dev/null | tr -d '\r' || true; }

# line_switch_word SWITCH UNTIL: "on" while the switch is on or SipNShip holds
# the order (a lease that is a time), "off" when neither. Pure.
line_switch_word() {
  lsww_sw=$(printf '%s' "${1:-}" | tr -d '\r' | tr '[:upper:]' '[:lower:]')
  lsww_until=$(printf '%s' "${2:-}" | tr -d '\r')
  if [ "$lsww_sw" = on ]; then echo on; return 0; fi
  case "$lsww_until" in ''|none) echo off ;; *) echo on ;; esac
}

# line_switch_live: line_switch_word from the repository's variables read now,
# with the queue's own sign-in; "unknown" when either cannot be read (a 404 is
# a variable not set).
line_switch_live() {
  lsl_sw=$(gh_write api "repos/{owner}/{repo}/actions/variables/CI_LINE" --jq .value 2>&1) || case "$lsl_sw" in
    *"HTTP 404"*|*"Not Found"*) lsl_sw="" ;; *) echo unknown; return 0 ;; esac
  lsl_until=$(gh_write api "repos/{owner}/{repo}/actions/variables/CI_LINE_UNTIL" --jq .value 2>&1) || case "$lsl_until" in
    *"HTTP 404"*|*"Not Found"*) lsl_until="" ;; *) echo unknown; return 0 ;; esac
  line_switch_word "$lsl_sw" "$lsl_until"
}

# line_batch_wait SHA: wait for the line's verdict on the batch's head, every
# thirty seconds, for as long as the queue waits for a run (wait_minutes).
# Every fourth look, the first included, the switch is read too: once it is
# off and SipNShip holds nothing, the line sends nothing more, and the batch's
# checks were handed back to GitHub. 0 green; 1 red; 3 with no verdict in the
# time, the line unable to check it yet, or the order handed back, each of
# which leaves the batch open for the next run of the queue, as a run still
# going does, and sets aside none of its changes.
line_batch_wait() {
  lbw_start=$(date +%s); lbw_tick=0
  say "This batch's own run left its checks to SipNShip's line, which runs them ahead of every waiting change; waiting for the line's result."
  while :; do
    lbw_states=$(gh api "repos/{owner}/{repo}/commits/$1/statuses?per_page=100" --jq '.[] | select(.context == "CI passed") | [.state, (.description // "")] | @tsv' 2>/dev/null) || lbw_states=""
    case "$(line_status_word "$lbw_states")" in
      green) say "SipNShip's line checked this batch, and every check passed."; return 0 ;;
      red) say "SipNShip's line checked this batch, and a check failed."
        # The closing note names what the line said; the batch's own run passed (it handed over), so its checks name nothing.
        lbw_why=$(printf '%s\n' "$lbw_states" | tr -d '\r' | awk -F'\t' 'NF { print $2; exit }')
        bpo_said="The batch failed in SipNShip's line${lbw_why:+: ${lbw_why#Failed: }}. Nothing merged; closed so the next batch starts clean. The member pull requests are untouched."
        return 1 ;;
      refused)
        say "SipNShip's line cannot check this batch yet: it needs a kind of check the line does not start yet. The batch stays open, and none of its changes is set aside for it."
        return 3 ;;
    esac
    if [ $((lbw_tick % 4)) -eq 0 ] && [ "$(line_switch_live)" = off ]; then
      say "SipNShip handed the order of the checks back to GitHub while this batch waited, so its checks start again on their own; it stays open, and the next run of the queue reads them."
      return 3
    fi
    lbw_tick=$((lbw_tick + 1))
    if [ $(( $(date +%s) - lbw_start )) -gt $(( ${wait_minutes:-30} * 60 )) ]; then
      say "Waited ${wait_minutes:-30} minutes for SipNShip's line to check this batch; it stays open, and the next run of the queue lands it once it has passed."
      return 3
    fi
    sleep "${QUEUE_LINE_POLL_SECONDS:-30}"
  done
}

# batch_line_take: after the wait for the batch's own run (bw_code, and run_id,
# the run that wait read). When that run, a run for the pull request itself,
# failed (the sign-off then failed on purpose) or passed (it handed over, with a
# waiting status that stays until the line speaks) only because the switch left
# its checks to the line, bw_code becomes
# the line's verdict and bw_line is "yes", so the required check is read from
# the line's status, not from the skipped run. Anything else is left exactly
# as it was. One read of the run, made only for a red batch.
batch_line_take() {
  bw_line=""
  [ "${bw_code:-0}" -le 1 ] || return 0 # a red run, or a green one: the sign-off hands over to the line and passes (signoff-line.sh)
  [ -n "${run_id:-}" ] || return 0
  blt_view=$(gh run view "$run_id" --json event,jobs --jq '.event, (.jobs[] | [.name, .status, (.conclusion // "")] | @tsv)' 2>/dev/null) || return 0
  blt_view=$(printf '%s\n' "$blt_view" | tr -d '\r')
  [ "$(printf '%s\n' "$blt_view" | head -n 1)" = pull_request ] || return 0
  [ "$(line_left_jobs "$(printf '%s\n' "$blt_view" | sed 1d)")" = yes ] || return 0
  bw_line=yes; bw_code=0
  line_batch_wait "$batch_sha" || bw_code=$?
  return 0
}
