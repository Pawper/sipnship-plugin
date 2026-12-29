#!/bin/sh
# The bound a look keeps around the plan, and the words a tick reads when the
# plan runs out of time (#3541). Text in, text out, so every case is checked
# without starting a process.
#
# Why the look needs a bound of its own, when the plan already keeps one: a
# tick allows the whole look a few minutes and ends it by its process id. On
# this project's Windows machines every `$(...)` the plan runs is a real
# process sharing the plan's own command line, so a plan deep in nested reads
# is a chain of shells five to seven generations long, all in one process
# group. Ending the top of that chain by its process id leaves the rest
# orphaned and still working, which is what two sessions read as the plan
# "re-executing itself" (#1794, then again on #3541). `timeout` ends the whole
# group instead, so the bound a look keeps has to be reached by `timeout`,
# under the time a tick allows, rather than by the tick's own kill.
#
# The plan's own inner bound is set below the look's, so in the ordinary case
# the plan stops itself and says so in its own words, and the look's bound is
# only the backstop.

# plan_bound_line SECONDS
# The line a tick reads when the plan was stopped at its bound. It opens with
# "not published:", the words a look already looks for, so a tick that reads
# nothing else still learns the plan ran out of time.
# STAGE, when given (plan_bound_stage_of), is the step the plan was in, so the line says which step spent the time (#3641, #3645).
plan_bound_line() {
  if [ -n "${2:-}" ]; then
    printf 'not published: the plan did not finish in %s seconds (it was in the step "%s"), so the Work tab still shows the last round it was given.\n' "$1" "$2"
  else
    printf 'not published: the plan did not finish in %s seconds, so the Work tab still shows the last round it was given.\n' "$1"
  fi
}

# plan_bound_stage_of FILE
# The step the plan was last in, read from the one line plan_stage keeps in FILE
# (PLAN_STAGE_FILE): "plan: stage NAME, Ns in" gives "NAME, Ns in". Nothing when
# the file is missing or empty, so a plan that never reached a stage says none.
plan_bound_stage_of() {
  [ -n "${1:-}" ] && [ -f "$1" ] || return 0
  tr -d '\r' < "$1" 2>/dev/null | sed -n 's/^plan: stage \(.*\)$/\1/p' | tail -n 1
}

# plan_unfinished TEXT RC
# "yes" when the plan did not finish: its bound was reached (RC), or it stopped itself
# on its own time bound, so it proposed nothing and a tick has no plan to read (#3645).
plan_unfinished() {
  if [ "$(plan_bound_stopped "${2:-0}")" = yes ]; then echo yes; return 0; fi
  if printf '%s\n' "$1" | tr -d '\r' | grep -qE '^stop: (plan did not finish|the plan ran past)'; then echo yes; else echo no; fi
}

# plan_bound_no_proposal
# The standing line for a plan that ended in time but proposed nothing.
plan_bound_no_proposal() {
  printf 'not published: the plan printed no proposal, so the Work tab still shows the last round it was given.\n'
}

# plan_published_line TEXT RC SECONDS
# The one line a look prints for what the plan did. TEXT is the plan's output,
# RC the code it ended with (124 is the word `timeout` uses for a bound
# reached, 137 for one it had to end harder) and SECONDS the bound that was
# allowed. A plan that published its round before it ran long keeps its own
# line, because the round did reach the tab; one stopped with nothing
# published says the bound was reached, naming it.
plan_published_line() {
  pbl_said=$(printf '%s\n' "$1" | tr -d '\r' | grep -E '^(published|not published):' | tail -n 1)
  if [ "$(plan_bound_stopped "${2:-0}")" = yes ]; then
    case "$pbl_said" in
      'published:'*) printf '%s\n' "$pbl_said" ;;
      *) plan_bound_line "${3:-}" "${4:-}" ;;
    esac
    return 0
  fi
  if [ -n "$pbl_said" ]; then printf '%s\n' "$pbl_said"; else plan_bound_no_proposal; fi
}

# plan_bound_group PSROWS GROUP
# The processes still in a bound's own process group, the deepest of the chain
# first and its leader last. PSROWS are ps's own columns (PID, PPID, PGID,
# with or without its header row). Deepest first because a shell still alive
# when its child is ended can fork a fresh one, which is how an orphaned chain
# outlived a kill of its top. Nothing is printed when the group has gone,
# which is the ordinary case once `timeout` has ended it.
plan_bound_group() {
  printf '%s\n' "$1" | tr -d '\r' | awk -v g="${2:-}" '
    $1 ~ /^[0-9]+$/ && $3 == g { pid[++n] = $1; par[$1] = $2; ing[$1] = 1 }
    END {
      if (n == 0) exit
      maxd = 0
      for (i = 1; i <= n; i++) {
        p = pid[i]; d = 0; q = p
        # Up to the leader, counting the generations, never past a parent
        # outside the group or a row that names itself its own parent.
        for (h = 0; h < 64; h++) {
          if (!(q in par)) break
          u = par[q]
          if (!(u in ing) || u == q) break
          q = u; d++
        }
        dep[p] = d
        if (d > maxd) maxd = d
      }
      for (d = maxd; d >= 0; d--) for (i = 1; i <= n; i++) if (dep[pid[i]] == d) print pid[i]
    }'
}

# plan_bound_sweep GROUP
# Ends anything left in a bound's process group, deepest first. Best effort and
# always quiet: with the group already gone, which is what `timeout` leaves,
# there is nothing to end and nothing to say.
plan_bound_sweep() {
  [ -n "${1:-}" ] || return 0
  command -v ps >/dev/null 2>&1 || return 0
  for pbs_pid in $(plan_bound_group "$(ps 2>/dev/null)" "$1"); do
    kill -9 "$pbs_pid" 2>/dev/null || true
  done
  return 0
}

# plan_bound_run [--errs] SECONDS OUTFILE SCRIPT [ARGS...]
# Runs a step of the look under the look's own bound, leaving its output in
# OUTFILE with any null byte dropped (a null byte in the plan made later reads
# warn, #3297). With --errs the step's error stream is kept in OUTFILE beside
# its output, as a caller that reads both needs; without it, errors are
# dropped, as the plan's are. Returns the code the run ended with, so 124 says
# the bound was reached. With no `timeout` on the machine the step runs
# unbounded, as it did before: a look that cannot bound it still reports
# whatever it says.
plan_bound_run() {
  pbr_errs=no
  [ "${1:-}" != --errs ] || { pbr_errs=yes; shift; }
  pbr_secs=$1; pbr_out=$2; shift 2
  : > "$pbr_out" 2>/dev/null || true
  pbr_tmp=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null) || pbr_tmp="$pbr_out.raw"
  if command -v timeout >/dev/null 2>&1; then
    # Backgrounded only to learn the group the bound holds; waited for at once,
    # so the look never polls and never outlasts the bound.
    if [ "$pbr_errs" = yes ]; then
      timeout -k 10 "$pbr_secs" sh "$@" >"$pbr_tmp" 2>&1 &
    else
      timeout -k 10 "$pbr_secs" sh "$@" >"$pbr_tmp" 2>/dev/null &
    fi
    pbr_group=$!
    wait "$pbr_group"; pbr_rc=$?
    plan_bound_sweep "$pbr_group"
  elif [ "$pbr_errs" = yes ]; then
    sh "$@" >"$pbr_tmp" 2>&1; pbr_rc=$?
  else
    sh "$@" >"$pbr_tmp" 2>/dev/null; pbr_rc=$?
  fi
  tr -d '\000' < "$pbr_tmp" > "$pbr_out" 2>/dev/null || true
  rm -f "$pbr_tmp" 2>/dev/null || true
  return "$pbr_rc"
}

# plan_bound_self SCRIPT [ARGS...]
# The plan's own bound around its whole run (#1937), lifted out of plan.sh so
# the bound and its words live in one place. With PLAN_BOUNDED already set
# this is the bounded run itself and the function returns at once; otherwise
# the run is started again under the bound and this shell ends with whatever
# it said, so a tick is never lost to a run that does not finish.
#
# -k ends a run that ignores the first word a little later, and with it the
# whole process group: every `$(...)` the plan makes is a process of its own
# sharing its command line, so a plan deep in nested reads is a chain of
# shells several generations long, and the group is what has to end rather
# than the shell at its top. Ending only the top leaves the rest orphaned and
# still working, which is what two reports read as this script re-executing
# itself (#1794, then #3541).
plan_bound_self() {
  [ -z "${PLAN_BOUNDED:-}" ] || return 0
  command -v timeout >/dev/null 2>&1 || return 0
  PLAN_BOUNDED=1 timeout -k 10 "$(( ${PLAN_SECONDS:-600} + ${PLAN_PUBLISH_GRACE:-0} ))" sh "$@"; pbself_rc=$?
  if [ "$(plan_bound_stopped "$pbself_rc")" = yes ]; then
    pbself_stage=$(plan_bound_stage_of "${PLAN_STAGE_FILE:-}")
    echo "plan did not finish in ${PLAN_SECONDS:-600} seconds and was stopped${pbself_stage:+ in the step \"$pbself_stage\"}; the round has nothing to propose until it does."
    plan_bound_line "${PLAN_SECONDS:-600}" "$pbself_stage"
    echo "stop: plan did not finish"
    exit 124  # timeout's own word, so the look reads a stopped plan as stopped and keeps the last finished one (#3876)
  fi
  exit "$pbself_rc"
}

# plan_bound_stopped RC
# Whether a bound was reached: `timeout` says 124 for a step it stopped, and
# 137 for one it had to end harder once the grace after that ran out.
plan_bound_stopped() {
  case "${1:-0}" in 124|137) echo yes ;; *) echo no ;; esac
}

# plan_soft_deadline
# The second of the plan's own clock after which it reads no more issues' comments (plan-ready-lib.sh), leaving the
# rest of the bound to what follows (#3714): PLAN_SOFT_SECONDS when set, else ten seconds before the late mark
# (plan_late_at, before the bound the look gave it, PLAN_SECONDS), or half that bound when it is short;
# else none, so a plan run by hand with no bound has no deadline. Every ready issue is placed either way (#3955).
plan_soft_deadline() {
  case "${PLAN_SOFT_SECONDS:-}" in ''|*[!0-9]*) ;; *) echo "$PLAN_SOFT_SECONDS"; return 0 ;; esac
  case "${PLAN_SECONDS:-}" in ''|*[!0-9]*) return 0 ;; esac
  if [ "$PLAN_SECONDS" -gt 80 ]; then echo $(($(plan_late_at) - 10)); else echo $((PLAN_SECONDS / 2)); fi
}

# plan_hold_read COMMAND [ARGS...] (#5231): runs one of the plan's whole-board hold reads (each lists every open issue over REST)
# unless the plan has reached its soft deadline, when it reads nothing and says nothing; the plan then counts as late
# (plan_is_late_by_soft) and publishes as a partial look, so a long ready list never runs the look out of time with no round.
plan_hold_read() {
  [ "$(plan_time_short "$(plan_elapsed)" "$(plan_soft_deadline)")" = yes ] && return 0
  "$@"
}

# plan_is_late_by_soft: yes once the plan's clock is at its soft deadline, so a hold read was skipped or may have been.
plan_is_late_by_soft() {
  plan_time_short "$(plan_elapsed)" "$(plan_soft_deadline)"
}

# plan_time_short NOW DEADLINE
# yes when a deadline is set and NOW has reached it.
plan_time_short() {
  case "${2:-}" in ''|*[!0-9]*) echo no; return 0 ;; esac
  [ "${1:-0}" -ge "$2" ] 2>/dev/null && echo yes || echo no
}

# plan_late_now SECONDS_RUN
# "yes" once the plan has run to its late mark (plan_late_at): PLAN_LATE_SECONDS when set, else ahead of the bound the look
# gave it (PLAN_SECONDS), else never (a plan run by hand with no bound). Past it the plan reads nothing more (whether
# green work waits for a drain, a release, a deploy) and publishes what it has, so a slow look still publishes (#3876).
plan_late_now() {
  plan_time_short "${1:-0}" "$(plan_late_at)"
}

# plan_elapsed: the seconds the plan has run: SECONDS where the shell keeps it, else the clock against PLAN_T0 (the
# plan's start, set by plan.sh), since dash, the sh of Debian and Ubuntu, has no SECONDS; 0 when neither is known.
plan_elapsed() {
  plan_tick; echo "$plan_el"
}

# plan_tick: plan_elapsed's answer left in plan_el, with no process started where the shell keeps SECONDS, so a step
# that asks on every GitHub call or every issue costs nothing for it (#3876); only dash reads the clock.
plan_tick() {
  if [ -n "${SECONDS:-}" ]; then plan_el=$SECONDS
  else case "${PLAN_T0:-}" in ''|*[!0-9]*) plan_el=0 ;; *) plan_el=$(( $(date +%s) - PLAN_T0 )) ;; esac; fi
}

# plan_time_left: the seconds left before the bound the look gave the plan (PLAN_SECONDS), or nothing with no bound.
plan_time_left() {
  case "${PLAN_SECONDS:-}" in ''|*[!0-9]*) return 0 ;; esac
  ptl=$(( PLAN_SECONDS - $(plan_elapsed) )); [ "$ptl" -ge 0 ] || ptl=0; echo "$ptl"
}

# plan_late_at: the late mark in seconds of the plan's run, or nothing with no bound. Past it the plan's gh makes no more
# reads (issue-reads-lib.sh) and reads them as not known, so a slow look publishes inside its bound. Forty seconds are
# left for the work after the reads and, on a bound over 100 seconds, up to twenty more as the publish's floor (#6136).
plan_late_at() {
  case "${PLAN_LATE_SECONDS:-}" in ''|*[!0-9]*) ;; *) echo "$PLAN_LATE_SECONDS"; return 0 ;; esac
  case "${PLAN_SECONDS:-}" in ''|*[!0-9]*) return 0 ;; esac
  [ "$PLAN_SECONDS" -gt 40 ] || return 0
  pla_floor=$((PLAN_SECONDS - 100)); [ "$pla_floor" -ge 0 ] || pla_floor=0; [ "$pla_floor" -le 20 ] || pla_floor=20
  echo $((PLAN_SECONDS - 40 - pla_floor))
}

# plan_publish_grace LOOK_SECONDS PLAN_SECONDS
# The seconds a plan may run past its own bound to finish publishing: what the look allows beyond that bound, less
# five for the plan to end in, or none (#6136).
plan_publish_grace() {
  ppg=$(( ${1:-0} - ${2:-0} - 5 )); [ "$ppg" -ge 0 ] || ppg=0; echo "$ppg"
}

# plan_unpublished_why PLAN_TEXT WHY
# The reason a look that starts nothing gives. When the plan was made, was not published and no earlier round stands,
# "no proposal yet" alone would hide the first two, so the line says them; any other reason is left as it is (#6136).
plan_unpublished_why() {
  case "$2" in "no proposal on issue "*) ;; *) printf '%s\n' "$2"; return 0 ;; esac
  puw=$(printf '%s\n' "$1" | tr -d '\r' | sed -n 's/^not published: //p' | tail -n 1)
  case "$1" in *"proposal for "*) ;; *) puw="" ;; esac
  if [ -n "$puw" ]; then printf 'the plan was made but not published (%s), and no earlier round stands, so nothing starts\n' "$puw"; else printf '%s\n' "$2"; fi
}

# plan_late_note: the plain line a late plan adds, saying what it did not read.
plan_late_note() {
  printf 'note: this look ran short of time, so it stopped reading GitHub partway and did not check whether finished changes are waiting to land, a release is due, or whether landed work has gone live\n'
}

# plan_keep_last PLAN_TEXT KEEP_FILE
# Keeps a finished plan's text as the last finished plan (#3722). Only a plan that printed its proposal
# is kept; one stopped for time never is.
plan_keep_last() {
  case "$1" in *"proposal for "*) ;; *) return 0 ;; esac
  printf '%s\n' "$1" > "$2" 2>/dev/null || true
}

# plan_last_line AGE_SECONDS
# What a look says when the plan ran out of time and the last finished plan stands in for it.
plan_last_line() {
  printf 'the plan ran out of time, so the last finished plan (%s minutes old) stands in for it and owed requests are still answered.\n' "$(( ${1:-0} / 60 ))"
}
