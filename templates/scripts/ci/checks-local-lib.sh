#!/bin/sh
# What checks-local.sh does about time before a push (#3905); sourced by it, functions only.
# The allowance: CHECKS_LOCAL_SECONDS in the environment, else a line "CHECKS_LOCAL_SECONDS": "N" in
# .claude/settings.local.json or .claude/settings.json (this checkout's, then the main checkout's), read at every
# run so a session can set it with no restart; else 300, since a machine with its build machines busy takes three
# times as long as a quiet one. A value that is not a whole positive number is the default. The run always ends by
# itself, with a refusal, inside the push guard's own limit: the allowance is cut to what fits (checks_limit), and
# the time is counted on the clock, not in turns. Every 30 s a line on stderr says which steps still run. A step that
# passed is kept in .scratch/checks-local-passed.txt for the commit, working tree and body it ran on, so a second
# try runs only the rest (CHECKS_LOCAL_NOCACHE=1 runs them all). A step that runs out of time is ended with
# everything it started, so a second try never doubles the load.

# checks_limit: the seconds the whole run may take, from its start. A hook is started with CLAUDE_PLUGIN_ROOT set, and
# the plugin's hooks.json says how long it lets the push guard run; the run keeps a minute inside that. The script and
# the hook ship separately, so a limit that cannot be read is taken to be the old one (90 s, so 30). Run by hand, or
# by a dispatched run, no hook is waiting.
checks_limit() {
  if [ -z "${CLAUDE_PLUGIN_ROOT:-}" ]; then echo 3600; return 0; fi
  cl_t=$(awk '/pre-bash/ { f = 1 } f && /"timeout"/ { gsub(/[^0-9]/, ""); print $0 + 0; exit }' "$CLAUDE_PLUGIN_ROOT/hooks/hooks.json" 2>/dev/null)
  case "$cl_t" in ''|0) echo 30 ;; *) cl_t=$((cl_t - 60)); [ "$cl_t" -ge 5 ] || cl_t=5; echo "$cl_t" ;; esac
}

# checks_budget TOP: the allowance asked for, in whole seconds; 300 when none is set or it is not a whole positive number.
checks_budget() {
  cb=${CHECKS_LOCAL_SECONDS:-}
  if [ -z "$cb" ]; then
    cb_common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git/*$##')
    for cb_f in "$1/.claude/settings.local.json" "$1/.claude/settings.json" "$cb_common/.claude/settings.local.json" "$cb_common/.claude/settings.json"; do
      [ -f "$cb_f" ] || continue
      cb=$(sed -n 's/.*"CHECKS_LOCAL_SECONDS"[[:space:]]*:[[:space:]]*"\{0,1\}\([^",}[:space:]]*\).*/\1/p' "$cb_f" | head -n 1 | tr -d '\r')
      [ -z "$cb" ] || break
    done
  fi
  case "$cb" in ''|*[!0-9]*) echo 300; return 0 ;; esac
  cb=$(printf '%s' "$cb" | sed 's/^0*//')
  case "$cb" in '') echo 300 ;; ??????????*) echo 999999999 ;; *) echo "$cb" ;; esac
}

# checks_allowance TOP: sets budget (the seconds the steps get, from now), until (the clock time it ends) and capped
# (1 when the allowance asked for did not fit before the push guard's own limit, which is hard, a clock time).
checks_allowance() {
  budget=$(checks_budget "$1"); capped=0; budget_from=$(checks_source "$1")
  ca_now=$(date +%s); ca_room=$((hard - ca_now)); [ "$ca_room" -ge 0 ] || ca_room=0
  if [ "$budget" -gt "$ca_room" ]; then budget=$ca_room; capped=1; fi
  until=$((ca_now + budget))
}

# checks_source TOP: where the allowance came from, in words: the environment wins over a settings file, and a file
# over the default.
checks_source() {
  [ -z "${CHECKS_LOCAL_SECONDS:-}" ] || { echo "the environment's CHECKS_LOCAL_SECONDS"; return 0; }
  cs_common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git/*$##')
  for cs_f in "$1/.claude/settings.local.json" "$1/.claude/settings.json" "$cs_common/.claude/settings.local.json" "$cs_common/.claude/settings.json"; do
    [ -f "$cs_f" ] || continue
    grep -q '"CHECKS_LOCAL_SECONDS"' "$cs_f" 2>/dev/null || continue
    echo "${cs_f#$1/}"; return 0
  done
  echo "the default"
}

# checks_kill PID: PID and everything under it, found through the process table, which is read once.
checks_kill() {
  ck_all=$(ps -ef 2>/dev/null | awk -v root="$1" '
    $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ { par[$2] = $3; pid[++c] = $2 }
    END { out[root] = 1
      do { ch = 0; for (i = 1; i <= c; i++) if (!(pid[i] in out) && (par[pid[i]] in out)) { out[pid[i]] = 1; ch = 1 } } while (ch)
      for (k in out) print k }')
  [ -n "$ck_all" ] || ck_all=$1
  kill $ck_all 2>/dev/null || :; sleep 1; kill -9 $ck_all 2>/dev/null || :
  return 0
}

# checks_wait TMP FIRST LAST PIDS UNTIL [ALLOWANCE]: until every step from FIRST to LAST has a result or the clock reaches
# UNTIL (seconds since the epoch), the steps still running named every 30 s with ALLOWANCE, the seconds the steps were
# given (else UNTIL less the wait's own start, a second short when the clock turned on the way); what is still going at
# the end is ended, with everything it started.
checks_wait() {
  cw_t0=$(date +%s); cw_next=$((cw_t0 + 30))
  while :; do
    cw_run=""; cw_i=$2
    while [ "$cw_i" -le "$3" ]; do
      [ -f "$1/$cw_i.rc" ] || cw_run="$cw_run, $(cat "$1/$cw_i.name")"
      cw_i=$((cw_i + 1))
    done
    [ -n "$cw_run" ] || break
    cw_now=$(date +%s)
    if [ "$cw_now" -ge "$5" ]; then for cw_p in $4; do checks_kill "$cw_p"; done; break; fi
    if [ "$cw_now" -ge "$cw_next" ]; then
      printf 'Still running after %s s (the allowance is %s s):%s\n' "$((cw_now - cw_t0))" "${6:-$(($5 - cw_t0))}" "${cw_run#,}" >&2
      cw_next=$((cw_now + 30))
    fi
    sleep 1
  done
  for cw_p in $4; do wait "$cw_p" 2>/dev/null; done
  return 0
}

# checks_kept FILE KEY: the steps kept for KEY, one a line (nothing when the file is for another try).
checks_kept() {
  [ -z "${CHECKS_LOCAL_NOCACHE:-}" ] && [ -f "$1" ] && [ "$(sed -n 1p "$1" | tr -d '\r')" = "$2" ] && sed 1d "$1" | tr -d '\r'
  return 0
}

# checks_inputs NAME COMMANDS READS NBODY: the line that says a step's files are as they were, "HASH<TAB>NAME", or nothing when
# the step names no files it reads. The hash covers the step's commands (so a changed ci.yml step runs again), the scripts
# those commands run, and the files READS names (git pathspecs): what the index has there, what the working tree has changed
# since the commit, and the untracked ones; and the body when the step reads it (#3969).
checks_inputs() {
  ci_reads=$3
  [ -n "$(printf '%s' "$ci_reads" | tr -d ' ')" ] || return 0
  ci_scripts=$(printf '%s\n' "$2" | sed -n 's/^\(sh\|node\) \([^ ]*\).*$/\2/p' | tr '\n' ' ')
  ci_sum=$({
    printf '%s\n' "$2"
    git ls-files -s -- $ci_reads $ci_scripts 2>/dev/null
    git diff "$CHECKS_HEAD" -- $ci_reads $ci_scripts 2>/dev/null
    git ls-files -o --exclude-standard -z -- $ci_reads $ci_scripts 2>/dev/null | xargs -0 -r git hash-object 2>/dev/null
    [ "$4" != 1 ] || printf '%s' "$pr_text"
  } | cksum | cut -d' ' -f1)
  printf '%s\t%s\n' "$ci_sum" "$1"
}

# checks_remember: what this run learned, kept for the next: the inputs of every step that passed (the earlier ones of other
# steps stay), and one line a step of this run's time, in .scratch, then sent to the service where the project is connected.
checks_remember() {
  [ "$mode" = local ] || return 0
  cr_i=1; cr_times=""
  while [ "$cr_i" -le "$n" ]; do
    cr_rc=$(cat "$tmp/$cr_i.rc" 2>/dev/null || echo timeout)
    cr_name=$(cat "$tmp/$cr_i.name")
    case "$cr_rc" in
      timeout) cr_s=$(( $(date +%s) - $(cat "$tmp/$cr_i.t0" 2>/dev/null || echo "$start") )); cr_r=timeout ;;
      0) cr_s=$(cat "$tmp/$cr_i.secs" 2>/dev/null || echo 0); cr_r=passed
         [ ! -f "$tmp/$cr_i.fp" ] || fp_now="$fp_now$(cat "$tmp/$cr_i.fp")
" ;;
      *) cr_s=$(cat "$tmp/$cr_i.secs" 2>/dev/null || echo 0); cr_r=failed ;;
    esac
    cr_times="$cr_times$cr_name	$cr_s	$cr_r
"
    cr_i=$((cr_i + 1))
  done
  printf '%s%s' "$cr_times" "$times_kept" > "$times_file" 2>/dev/null
  if [ -n "$fp_now" ]; then
    { printf '%s' "$fp_now"; [ ! -f "$steps_file" ] || cat "$steps_file"; } | tr -d '\r' | awk -F'\t' '$0 != "" && !seen[$2]++' | head -n 200 > "$steps_file.new" 2>/dev/null && mv "$steps_file.new" "$steps_file"
  fi
  checks_send_times
}

# checks_send_times: the lines of checks-local-times.txt to the service, so Cost counts them beside the jobs' time. Only where
# the project is connected, never offline, never for long: a call that fails is lost, since the push is not held for a count.
checks_send_times() {
  [ "${CHECKS_LOCAL_OFFLINE:-0}" != 1 ] || return 0
  [ -s "$times_file" ] || return 0
  command -v curl >/dev/null 2>&1 && command -v node >/dev/null 2>&1 && [ -f scripts/ci/service-auth.sh ] || return 0
  [ -n "${QUEUE_SERVICE_AUTH_LOADED:-}" ] || { . scripts/ci/service-auth.sh; QUEUE_SERVICE_AUTH_LOADED=1; }
  service_sign_in || return 0
  cs_json=$(node -e 'const l = require("fs").readFileSync(process.argv[1], "utf8").split("\n").filter(Boolean).map((x) => x.split("\t")); process.stdout.write(JSON.stringify({ steps: l.map(([name, seconds, result]) => ({ name, seconds: Number(seconds), result })) }))' "$times_file" 2>/dev/null) || return 0
  [ -n "$cs_json" ] || return 0
  ( printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 5 -o /dev/null -X POST -H @- -H 'content-type: application/json' --data "$cs_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/check-steps" ) </dev/null >/dev/null 2>&1 &
  return 0
}

# checks_more: the line that says how to allow a push longer, or that it cannot be allowed longer than this.
checks_more() {
  cm_most=$((hard - start))
  if [ "$capped" = 1 ] || [ "$budget" -ge "$((cm_most - 5))" ]; then
    printf 'This is the longest a push can wait here: %s s, because the push guard itself stops a little after that%s. Push again: the steps that passed are kept, so only these run, and CI runs these steps too.\n' "$cm_most" "$([ "$capped" != 1 ] || printf ' (the allowance asked for was cut to fit)')"
  else
    printf 'To give them longer, set "CHECKS_LOCAL_SECONDS": "%s" (at most %s) under "env" in %s (read at the next push, no restart), then push again: the steps that passed are kept, so only these run. CI runs these steps too.\n' "$cm_most" "$cm_most" "$settings_place"
  fi
}

# checks_report: the results of the steps, in the checks' own words, and the exit code (0 passed, 1 one failed, 3 not
# checked); the steps that passed are kept for the next try. Reads checks-local.sh's own variables.
checks_report() {
  failed=0; body_failed=0; timed_out=0; i=1
  while [ "$i" -le "$n" ]; do
    rc=$(cat "$tmp/$i.rc" 2>/dev/null || echo timeout)
    if [ "$rc" = timeout ]; then
      timed_out=$((timed_out + 1))
    elif [ "$rc" = 0 ]; then
      passed_now="$passed_now$(cat "$tmp/$i.name")
"
    else
      failed=$((failed + 1))
      [ ! -f "$tmp/$i.body" ] || body_failed=$((body_failed + 1))
      printf 'Failed: %s\n' "$(cat "$tmp/$i.name")"
      grep -v '^::warning::' "$tmp/$i.out" | sed 's/^/  /'
    fi
    i=$((i + 1))
  done
  # Apart from the failures: not a failure, so the push is not held for it.
  if [ "$timed_out" -gt 0 ]; then
    i=1; while [ "$i" -le "$n" ]; do [ -f "$tmp/$i.rc" ] || printf 'Did not finish in %s s (not a failure): %s\n' "$budget" "$(cat "$tmp/$i.name")"; i=$((i + 1)); done
    printf 'The allowance came from %s; the environment wins over a settings file.\n' "$budget_from"
    checks_more
  fi
  took=$(( $(date +%s) - start ))
  checks_remember
  # What passed is kept for the next try on this same commit, working tree and body.
  { printf '%s\n' "$cache_key"; printf '%s' "$passed_now"; } > "$passed_file" 2>/dev/null
  [ "$reused" -eq 0 ] || printf '%s steps passed on the earlier try of this same change and were not run again.\n' "$reused"
  [ -z "$skipped" ] || printf 'Not run here:%s\n' "$skipped"
  if [ -z "$body_from" ] && [ "$body_failed" -gt 0 ]; then
    printf 'No pull request body was found, so the steps that read it ran as if it were empty. Where a check above says a line in the body allows it (Spec:, Mock:, Design:, Deletes:), write the body to %s and push again.\n' "$body_file"
  fi
  if [ "$failed" -gt 0 ]; then
    printf '%s of %s quick checks failed (%ss). CI runs the same steps and would fail them too.\n' "$failed" "$n" "$took"
    exit 1
  fi
  if [ "$timed_out" -gt 0 ]; then
    printf 'Not checked: %s of %s quick checks did not finish in %s s. None failed, but a push is not let through unchecked (%ss).\n' "$timed_out" "$n" "$budget" "$took"
    exit 3
  else
    printf 'Quick checks passed: %s steps in %ss.\n' "$((n + reused))" "$took"
  fi
}
