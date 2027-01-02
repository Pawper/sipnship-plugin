#!/bin/sh
# Main's full gate after a quiet hour (gate-lib.sh says why).
#   sh scripts/ci/gate.sh decide [EVENT]  in the scheduled run's "gate" job:
#       prints "run" or "skip: <why>"; GATE_QUIET_MINUTES is the quiet time
#   sh scripts/ci/gate.sh last            the last gate that ran its tests:
#       "head-sha<TAB>conclusion<TAB>created-epoch", or nothing
#   sh scripts/ci/gate.sh why             "nostart" when the last gate was red with no test job
#       started (GitHub did not start the jobs); nothing otherwise
#   sh scripts/ci/gate.sh early-red       the line for a gate that failed before its
#       tests started (nothing when none did); early-red-count: how many in a row
#   sh scripts/ci/gate.sh close-misread
#                                         close a red-main note that misread a green main
#   sh scripts/ci/gate.sh failing         the last gate's failing tests, when it
#       failed: "part: test" per line, at most five, read from the failed
#       jobs' annotations; nothing when it passed or named none
#   sh scripts/ci/gate.sh inflight        the other runs of main waiting or running,
#       one line each (main-cover-lib.sh says the columns) (#4002)
#   sh scripts/ci/gate.sh landings [SHA]  the landings since the last green full
#       run, up to SHA (default main), newest first, one title per line
# Only a landing's own run of main (workflow_dispatch, on main) can stand aside
# (see cover); any read that fails means the tests run.
# The last gated head is read from GitHub, never kept in a file: the
# newest completed runs of ci.yml on main (the hourly schedule, or a
# landing's own dispatched check, which a workflow_dispatch run always
# runs in full too, #2973), and of those the first whose tests job ran.
# A run that failed only because a machine was lost (red-lib.sh lost_run)
# judged nothing: it reads as cancelled, so main's state and the deploy hold
# stay with the last run that did, and the head is checked again. Reading why
# a job failed needs checks: read; without it the run reads red (#6324).
# Needs GH_TOKEN; REST only.
here=$(dirname "$0")
. "$here/gate-lib.sh"
. "$here/tests-job-lib.sh"
TESTS_JOB=$(gate_tests_job); export TESTS_JOB
lost_lib=no; [ ! -f "$here/red-lib.sh" ] || { . "$here/red-lib.sh"; repo='{owner}/{repo}'; lost_lib=yes; }
cover_lib=no; [ ! -f "$here/main-cover-lib.sh" ] || { . "$here/main-cover-lib.sh"; cover_lib=yes; } # a project with this script and not the library: the tests run, no list
wf=${QUEUE_CI_WORKFLOW:-ci.yml}
to_epoch() { date -u -d "$1" +%s 2>/dev/null || date -u -j -f %Y-%m-%dT%H:%M:%SZ "$1" +%s 2>/dev/null; }
# runs_tsv [HEAD]: with HEAD, the scan ends at the first run on another head
# (the decision only asks whether HEAD was gated), so it costs one call a run
# on main's own head, never one for every run of the day. branch=main already
# excludes an ordinary pull request's own run (its branch is its head
# branch, not main); no event filter, so a landing's own dispatched check on
# main counts exactly as the hourly schedule does.
# A run the line started for one change is told by its title (ci.yml's run-name, "dispatched (PART) for #N") and passed
# over with no call, however many there are (#6021): the runs are read a hundred to a call, ten pages at most (GitHub
# lists no more than a thousand), and the jobs of at most fifty runs that can be a full check are read.
# A scan already made is handed in as GATE_RUNS_FILE (queue/gate-last.sh keeps one for the queue's picture, #6016), and
# `runs` prints the scan; the decision's own scan (with HEAD) is always read from GitHub.
runs_tsv() {
  only=${1:-}
  if [ -z "$only" ] && [ -n "${GATE_RUNS_FILE:-}" ] && [ -s "$GATE_RUNS_FILE" ]; then tr -d '\r' < "$GATE_RUNS_FILE"; return 0; fi
  rt_page=1; rt_read=0; rt_end=
  while [ -z "$rt_end" ] && [ "$rt_page" -le 10 ]; do
    rt_rows=$(gh api "repos/{owner}/{repo}/actions/workflows/$wf/runs?branch=main&status=completed&per_page=100&page=$rt_page${GATE_BEFORE:+&created=%3C%3D$GATE_BEFORE}" \
      --jq '.workflow_runs[] | [.id, .head_sha, (.conclusion // ""), .created_at, (if ((.display_title // "") | test("^dispatched (measure )?\\(.*\\) for #[0-9]+$")) then "line" else "main" end)] | @tsv' 2>/dev/null | tr -d '\r')
    [ -n "$rt_rows" ] || break
    while IFS="	" read -r id sha conc at kind; do
      [ "$kind" != line ] || continue
      [ -z "$only" ] || [ "$sha" = "$only" ] || { rt_end=yes; break; }
      [ "$rt_read" -lt 50 ] || { rt_end=yes; break; }
      rt_read=$((rt_read + 1))
      # "yes": a test job or main's "full" job ran. "other": neither, but another job of the checks ran and ended as the run did (a
      # project that names its jobs its own way): checks that started, never "red before its tests" nor a gate that skipped.
      ran=$(CONC="$conc" gh api "repos/{owner}/{repo}/actions/runs/$id/jobs?per_page=100" --jq 'if ([.jobs[] | select(.name == "dispatched" or (.name | startswith("dispatched "))) | select(.conclusion != "skipped")] | length) > 0 then "line" elif ([.jobs[] | select((.name | startswith(env.TESTS_JOB)) or .name == "full") | select(.conclusion != "skipped")] | length) > 0 then "yes" elif ([.jobs[] | select(.name != "gate" and (.name | startswith("report-") | not)) | select(.conclusion == env.CONC)] | length) > 0 then "other" else "no" end' 2>/dev/null </dev/null | tr -d '\r')
      [ "$ran" != line ] || continue # a run the line started for one change is never main's own check
      [ "$conc" != failure ] || [ "$lost_lib" != yes ] || [ "$(lost_run "$id" </dev/null)" != yes ] || conc=cancelled
      printf '%s\t%s\t%s\t%s\t%s\n' "$sha" "$conc" "$(to_epoch "$at")" "${ran:-no}" "$id"
      case "$ran:$conc" in yes:cancelled) ;; yes:*|other:success|other:failure) rt_end=yes; break ;; esac
    done <<RT_ROWS
$rt_rows
RT_ROWS
    [ "$(printf '%s\n' "$rt_rows" | grep -c .)" -ge 100 ] || break
    rt_page=$((rt_page + 1))
  done
}
# inflight: the other runs of main that wait or run, one line each: id, sha,
# status, created-epoch, event, gate (yes when its gate job is not skipped:
# a run for one pull request has it skipped), tests (yes when it has a tests job
# that is not skipped and has not finished). A run whose time or jobs could not
# be read is left out, so a failed read never adds a reason to stand aside.
inflight() {
  for st in queued waiting in_progress; do
    gh api "repos/{owner}/{repo}/actions/workflows/$wf/runs?branch=main&status=$st&per_page=20" --jq '.workflow_runs[] | [.id, .head_sha, .status, .created_at, .event] | @tsv' 2>/dev/null | tr -d '\r' \
      | while IFS="	" read -r id sha s at ev; do
          [ "$id" != "${GITHUB_RUN_ID:-}" ] || continue
          [ -n "$id" ] && [ -n "$at" ] || continue
          gt=$(gh api "repos/{owner}/{repo}/actions/runs/$id/jobs?per_page=100" --jq '[([.jobs[] | select(.name == "gate") | select(.conclusion != "skipped")] | length > 0), ([.jobs[] | select(.name | startswith(env.TESTS_JOB)) | select(.conclusion != "skipped") | select(.status != "completed")] | length > 0)] | map(if . then "yes" else "no" end) | @tsv' 2>/dev/null | tr -d '\r')
          [ -n "$gt" ] || continue
          printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$sha" "$s" "$(to_epoch "$at")" "$ev" "${gt%%	*}" "${gt#*	}"
        done
  done
}
# cover: a landing's own run of main (workflow_dispatch on main, no pull request
# number: the gate job does not run for one) stands aside only when BOTH a newer
# landing's run is in line AND tests of main are in line or running in another run
# (main-cover-lib.sh cover_decide). Prints "run" or "skip: ...". Unreadable own
# start time or run list: run.
cover() {
  [ "$cover_lib" = yes ] || { echo run; return; }
  c_at=$(gh api "repos/{owner}/{repo}/actions/runs/${GITHUB_RUN_ID:-0}" --jq .created_at 2>/dev/null | tr -d '\r')
  [ -n "$c_at" ] || { echo run; return; }
  cover_decide "${GITHUB_SHA:-}" "$(to_epoch "$c_at")" "$(inflight)"
}
case "$1" in
  inflight) inflight ;;
  landings)
    # One page of a hundred commits at a time, newest first, and no page past
    # the one that holds the nearest commit a finished run proved (that commit
    # is the cut). The finished runs are read once, after the first page: a
    # hundred to a call, ten pages at most, until ten that are main's own are
    # held, fifty kept. A run the line started for one change is told by its
    # title, as in runs_tsv, and takes no place among them, however many there
    # are (#6112). Only a run of a commit already read has its jobs read, each
    # at most once. So a stretch of one page is three reads (the commits, the
    # runs, the jobs of the run that proved main), and each further page is one
    # more.
    # A stretch with no proven commit in its first thousand commits, or a read
    # that fails, names nothing, never a short list.
    [ "$cover_lib" = yes ] || exit 0
    lg_to=${2:-main}; lg_c=; lg_from=; lg_runs=; lg_seen=; lg_page=1
    while [ "$lg_page" -le 10 ] && [ -z "$lg_from" ]; do
      lg_p=$(gh api "repos/{owner}/{repo}/commits?sha=$lg_to&per_page=100&page=$lg_page" --jq '.[] | [.sha] + (.commit.message | split("\n") | [.[0], (.[2] // "")]) + [(.parents[0].sha // "")] | @tsv' 2>/dev/null | tr -d '\r')
      [ -n "$lg_p" ] || break
      if [ -z "$lg_c" ]; then lg_c=$lg_p; else lg_c=$(printf '%s\n%s' "$lg_c" "$lg_p"); fi
      if [ "$lg_page" -eq 1 ]; then
        lg_rp=1; lg_n=0
        while [ "$lg_rp" -le 10 ] && [ "$lg_n" -lt 10 ]; do
          lg_rows=$(gh api "repos/{owner}/{repo}/actions/workflows/$wf/runs?branch=main&status=success&per_page=100&page=$lg_rp" \
            --jq '.workflow_runs[] | [.id, .head_sha, (if ((.display_title // "") | test("^dispatched (measure )?\\(.*\\) for #[0-9]+$")) then "line" else "main" end)] | @tsv' 2>/dev/null | tr -d '\r')
          [ -n "$lg_rows" ] || break
          lg_runs=$(printf '%s\n%s\n' "$lg_runs" "$lg_rows" | awk -F '\t' 'NF && $3 != "line" && n++ < 50')
          lg_n=$(printf '%s\n' "$lg_runs" | grep -c .)
          [ "$(printf '%s\n' "$lg_rows" | grep -c .)" -ge 100 ] || break
          lg_rp=$((lg_rp + 1))
        done
        [ -n "$lg_runs" ] || break
      fi
      # The runs of this page's commits, the commit nearest the head first.
      lg_cands=$(printf '%s\n' "$lg_p" | awk -F '\t' -v runs="$lg_runs" 'BEGIN { n = split(runs, r, "\n"); for (i = 1; i <= n; i++) { split(r[i], f, "\t"); if (f[2] != "") ids[f[2]] = ids[f[2]] " " f[1] } } ($1 in ids) { n = split(ids[$1], a, " "); for (k = 1; k <= n; k++) if (a[k] != "") print a[k] ":" $1 }')
      for lg_row in $lg_cands; do
        lg_id=${lg_row%%:*}
        case " $lg_seen " in *" $lg_id "*) continue ;; esac
        lg_seen="$lg_seen $lg_id"
        lg_ran=$(gh api "repos/{owner}/{repo}/actions/runs/$lg_id/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith(env.TESTS_JOB)) | select(.conclusion == "success")] | length' 2>/dev/null | tr -d '\r')
        case "$lg_ran" in ''|*[!0-9]*) lg_ran=0 ;; esac
        if [ "$lg_ran" -gt 0 ]; then lg_from=${lg_row#*:}; break; fi
      done
      # The runs held are those read with the first page, and a later page of commits can name no other: once every one has had its jobs read, the
      # rest of the thousand commits cannot hold a proven one, and reading them found nothing every time on a line that runs main's checks (#5431).
      [ -n "$lg_from" ] || [ -z "$(printf '%s\n' "$lg_runs" | awk -F '\t' -v seen="$lg_seen " 'NF && !index(seen, " " $1 " ")' | head -n 1)" ] && break
      lg_page=$((lg_page + 1))
    done
    [ -n "$lg_from" ] || exit 0
    # Each commit is marked when it is on main's own line (the head, then its first parent, and so on): a change
    # landed by hand through GitHub's button is there, a batch member's own commit is not.
    landing_subjects "$(printf '%s\n' "$lg_c" | awk -F '\t' -v f="$lg_from" '
      { sha[NR] = $1; subj[NR] = $2; ttl[NR] = $3; par[NR] = $4; at[$1] = NR }
      END {
        c = sha[1]; while (c != "" && (c in at) && !(c in on)) { on[c] = 1; c = par[at[c]] }
        for (i = 1; i <= NR; i++) { if (sha[i] == f) break; print subj[i] "\t" ttl[i] "\t" ((sha[i] in on) ? 1 : "") }
      }')" ;;
  runs) runs_tsv "${2:-}" ;; # with a commit, main's own runs of that commit alone (queue/halve.sh, #7313)
  close-misread)
    # A red-main note raised about a gate that never started, while main's last check before it had passed, is a
    # misreading: closed with one plain line once main reads green. Prints "closed #N" for each one.
    rows=$(gh api "repos/{owner}/{repo}/issues?labels=ci-red&state=open&per_page=20" --jq '.[] | select((.body // "") | test("ended red before its tests started|could not start its jobs")) | [.number, .created_at, ((.body | capture("/actions/runs/(?<r>[0-9]+)") | .r) // "")] | @tsv' 2>/dev/null | tr -d '\r')
    [ -n "$rows" ] || exit 0
    [ "$(last_gated "$(runs_tsv)" | cut -f2)" = success ] || exit 0
    [ ! -f "$here/ci-note.sh" ] || . "$here/ci-note.sh"
    command -v ci_note >/dev/null 2>&1 || ci_note() { gh api "repos/{owner}/{repo}/issues/$1/comments" -f body="$2"; }
    printf '%s\n' "$rows" | while IFS="	" read -r n at run; do
      # The run the note names must have ended, or it is not yet among the runs read.
      [ -z "$run" ] || [ "$(gh api "repos/{owner}/{repo}/actions/runs/$run" --jq .status 2>/dev/null </dev/null | tr -d '\r')" = completed ] || continue
      [ "$(last_gated "$(GATE_BEFORE=$at; GATE_RUNS_FILE=; runs_tsv)" | cut -f2)" = success ] || continue
      gh api -X PATCH "repos/{owner}/{repo}/issues/$n" -f state=closed >/dev/null 2>&1 </dev/null || continue
      ci_note "$n" "This was a misreading: main had not failed, so nothing here was broken. Closed by CI." >/dev/null 2>&1 </dev/null || true
      echo "closed #$n"
    done ;;
  last) last_gated "$(runs_tsv)" ;;
  why) gate_last_why "$(runs_tsv)" ;;
  early-red) gate_early_red_line "$(runs_tsv)" ;;
  early-red-count) gate_early_red_count "$(runs_tsv)" ;;
  early-red-run) gate_early_red_run "$(runs_tsv)" ;;
  failing)
    runs=$(runs_tsv)
    [ "$(last_gated "$runs" | cut -f2)" = failure ] || exit 0
    run=$(last_gated_run "$runs")
    [ -n "$run" ] || exit 0
    lines=$(gh api "repos/{owner}/{repo}/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name | startswith(env.TESTS_JOB)) | select(.conclusion == "failure") | [.id, .name] | @tsv' 2>/dev/null | tr -d '\r' | while IFS="	" read -r jid jname; do
      gh api "repos/{owner}/{repo}/check-runs/$jid/annotations" --jq '.[] | select((.title // "") | test(" failed at ")) | .message' 2>/dev/null | awk -v n="$jname" '{ print n "	" $0 }'
    done)
    gate_failing_tests "$lines" 5 ;;
  decide)
    head=$(gh api "repos/{owner}/{repo}/commits/main" --jq '.sha + "\t" + .commit.committer.date' 2>/dev/null | tr -d '\r')
    # A landing's own run: a by-hand or queued dispatch on main itself (the gate
    # job does not run for a dispatch that names one pull request). Every other
    # run, a batch's branch or any other ref, the hourly schedule, decides as
    # it always did.
    landing=no
    [ "${2:-}" != workflow_dispatch ] || [ "${GITHUB_REF:-refs/heads/main}" != refs/heads/main ] || landing=yes
    if [ -z "$head" ]; then
      if [ "$landing" = yes ]; then echo run; else echo "skip: main cannot be read"; fi
      exit 0
    fi
    quiet=${GATE_QUIET_MINUTES:-60}
    # The two-hourly backstop checks main whenever it moved since the last check, however lately it moved.
    [ -z "${GATE_SCHEDULE:-}" ] || [ "$GATE_SCHEDULE" != "${GATE_BACKSTOP_CRON:-}" ] || quiet=0
    # Not due on the quiet time alone: no run is read.
    early=$(gate_skip_early "${head%%	*}" "$(to_epoch "${head#*	}")" "$(date +%s)" "$quiet" "${2:-}")
    [ -z "$early" ] || { echo "$early"; exit 0; }
    gated=$(last_gated_ran "$(runs_tsv "${head%%	*}")")
    d=$(gate_decide "${head%%	*}" "$(printf '%s' "$gated" | cut -f1)" "$(to_epoch "${head#*	}")" "$(date +%s)" "$quiet" "${2:-}")
    if [ "$d" = run ] && [ "$landing" = yes ]; then d=$(cover); fi
    echo "$d" ;;
  *) echo "usage: gate.sh decide [EVENT] | last | early-red | early-red-count | failing | why | inflight | landings | close-misread" >&2; exit 2 ;;
esac
