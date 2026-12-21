#!/bin/sh
# Pure helpers for pausing the drain, the release workflows and the deploy
# gate. Loaded by scripts/ci/batch-lib.sh.

# pause_until NOW SPEC
# NOW in epoch seconds, SPEC a length: "2h", "45m", or bare minutes "90".
# Print the epoch the pause ends; nothing for a SPEC it cannot read.
pause_until() {
  case "$2" in
    *[hH]) pu_n=${2%[hH]}; pu_m=60 ;;
    *[mM]) pu_n=${2%[mM]}; pu_m=1 ;;
    *) pu_n=$2; pu_m=1 ;;
  esac
  case "$pu_n" in ''|*[!0-9]*) return 0 ;; esac
  echo $(( $1 + pu_n * pu_m * 60 ))
}

# resume_value: what --resume writes to end a pause. GitHub refuses an empty
# variable value (HTTP 422), so the pause ends by holding a time long past;
# the scheduled drain's skip step reads any time not after now as "not paused".
resume_value() { echo "1970-01-01T00:00:00Z"; }

# release_workflows DEPLOY_JSON: the release workflows listed under
# "releases" in .claude/deploy.json, one a line (also in sync-lib.sh).
release_workflows() {
  printf '%s' "$1" | tr -d '\r\n' | sed -n 's/.*"releases"[ \t]*:[ \t]*\[\([^]]*\)\].*/\1/p' | tr ',' '\n' | sed 's/[" \t]//g; /^$/d'
}

# package_version PACKAGE_JSON: the "version" a package.json holds, or nothing.
package_version() {
  printf '%s' "$1" | tr -d '\r' | sed -n 's/^[ \t]*"version"[ \t]*:[ \t]*"\([^"]*\)".*/\1/p' | head -n 1
}

# release_tag BEFORE AFTER PREFIX: the tag a landing pushes when it moves
# the version of the package whose release workflow runs on PREFIX tags:
# PREFIX plus AFTER's version when it differs from BEFORE's; nothing when
# it is the same or AFTER has none. BEFORE and AFTER are the package.json
# texts on the merge commit's first parent and on the merge commit. A
# release once waited half a day on a person to push the tag by hand.
release_tag() {
  rt_new=$(package_version "$2")
  [ -n "$rt_new" ] || return 0
  [ "$rt_new" = "$(package_version "$1")" ] && return 0
  printf '%s%s\n' "$3" "$rt_new"
}

# release_tag_wanted WORKFLOWS PREFIX: "yes" when a workflow's text (all
# of .github/workflows, joined) runs on a pushed tag PREFIX*, so a project
# without such a release never gets a tag it does not use.
release_tag_wanted() {
  if printf '%s\n' "$1" | grep -F -- "$2*" >/dev/null 2>&1; then echo yes; else echo no; fi
}

# release_tag_owed VERSION TAGS PREFIX: the tag main's version VERSION is
# still owed: PREFIX plus VERSION when no name in TAGS (a tag name a line)
# is that and VERSION is above every PREFIX tag there is. Nothing when it is
# tagged, when a higher release is out (an old version is never published
# again), and when there is no PREFIX tag at all: a first release is made by
# the landing that moves the version, never guessed at by a later run.
release_tag_owed() {
  [ -n "$1" ] || return 0
  rto_have=$(printf '%s\n' "$2" | tr -d '\r' | awk -v p="$3" 'index($0, p) == 1 { print substr($0, length(p) + 1) }')
  [ -n "$rto_have" ] || return 0
  ! printf '%s\n' "$rto_have" | grep -qxF "$1" || return 0
  [ "$(version_max "$1" $rto_have)" = "$1" ] || return 0
  printf '%s%s\n' "$3" "$1"
}

# Releases land in order. One evening two release changes were open at once,
# for 0.43.44 and 0.43.45; the second landed first, then the first, and main's
# version went back to 0.43.44 while the newest published tag was 0.43.45.

# version_max VERSION...: the highest of dotted numeric versions ("0.43.45"),
# a "v" or other prefix and any suffix after "-" ignored; nothing for none.
version_max() {
  printf '%s\n' "$@" | sed 's/^[^0-9]*//; s/-.*//' | awk -F. 'NF && $1 != "" { printf "%09d.%09d.%09d\t%s\n", $1, $2, $3, $0 }' | sort | tail -n 1 | cut -f2
}

# version_after VERSION: the next patch number ("0.43.46" after "0.43.45").
version_after() { printf '%s\n' "$1" | awk -F. '{ printf "%d.%d.%d\n", $1, $2, $3 + 1 }'; }

# release_refusal PR_VERSION MAIN_VERSION TAG_VERSION: why a change that sets
# the release version to PR_VERSION may not land, naming the number to use, or
# nothing when PR_VERSION is above both main's version and the newest release
# tag (either may be empty), or PR_VERSION is main's own (no release here).
release_refusal() {
  [ -n "$1" ] && [ "$1" != "$2" ] || return 0
  rr_top=$(version_max "$2" "$3")
  [ -n "$rr_top" ] || return 0
  [ "$rr_top" != "$1" ] && [ "$(version_max "$1" "$rr_top")" = "$1" ] && return 0
  rr_said="main is already at ${2:-no version}"; [ -n "$3" ] && rr_said="$rr_said and the newest release tag is $3"
  printf 'it releases %s, but %s; make it %s, one above the newer of the two, or close it if that release is already out\n' "$1" "$rr_said" "$(version_after "$rr_top")"
}

# queue_status LOCK_REASON LAST_LINE
# One line for --status: "running: a --drain started 12 minute(s) ago is
# still running (pid 4242); last line: ..." or "idle; last line: ...".
# LOCK_REASON is queue_lock_reason'\''s output, empty when no live queue
# holds the lock.
queue_status() {
  if [ -n "$1" ]; then printf 'running: %s' "$1"; else printf 'idle'; fi
  if [ -n "$2" ]; then printf '; last line: %s\n' "$2"; else printf '\n'; fi
}

# deploy_gate GREEN LAST_EPOCH NOW INTERVAL_MIN
# Why a deploy is held, or nothing when one is due: "N green PR(s)
# waiting" while another open pull request is green (it lands first, and
# one deploy carries both), or "last deploy M minutes ago, interval I" while
# the interval from .claude/deploy.json has not passed. LAST_EPOCH is empty
# when no deploy is recorded.
deploy_gate() {
  if [ "${1:-0}" -gt 0 ]; then
    if [ "$1" -eq 1 ]; then echo "1 green PR waiting"; else echo "$1 green PRs waiting"; fi
    return 0
  fi
  if [ -n "$2" ] && [ $(( $3 - $2 )) -lt $(( $4 * 60 )) ]; then
    echo "last deploy $(( ($3 - $2) / 60 )) minutes ago, interval $4"
  fi
}

# deploy_waits_for NUMBER LABELS SKIP
# "yes" when a green pull request may hold the deploy: the queue can still
# merge it now. A pull request this drain tried and left open (dropped for a
# conflict or left out; SKIP is their numbers, space-separated) or one
# labelled blocked never holds a deploy: once, a pull request the same
# drain had just dropped held every deploy for most of an hour. LABELS is
# comma-separated.
deploy_waits_for() {
  case " $3 " in *" $1 "*) echo no; return 0 ;; esac
  case ",$(printf '%s' "$2" | tr 'A-Z' 'a-z')," in *blocked*) echo no; return 0 ;; esac
  echo yes
}

# deploy_hold_bound HELD_DRAINS LAST_EPOCH NOW MAX_HOLD_MIN
# Why a deploy held for green pull requests goes anyway, or nothing: after
# two drains in a row held it, or when the last deploy is older than
# MAX_HOLD_MIN (QUEUE_DEPLOY_MAX_HOLD, default 30). With steady work there is
# always one more green pull request, so a hold without a bound never ends.
deploy_hold_bound() {
  if [ "${1:-0}" -ge 2 ]; then echo "held for $1 drains in a row; the limit is 2"; return 0; fi
  if [ -n "$2" ] && [ $(( $3 - $2 )) -ge $(( ${4:-30} * 60 )) ]; then
    echo "last deploy $(( ($3 - $2) / 60 )) minutes ago, over the ${4:-30}-minute bound"
  fi
}

# held_note N
# The line for N green pull requests on hold, which the gate does not wait
# for because a drain never lands them; nothing when N is 0.
held_note() {
  case "$1" in
    ''|0) ;;
    1) echo "deploy: 1 green PR on hold, not waited for" ;;
    *) echo "deploy: $1 green PRs on hold, not waited for" ;;
  esac
}

# deploy_state GREEN LAST_EPOCH NOW INTERVAL_MIN
# One line for --status and the brief: "deploy: held, 2 green PRs waiting;
# last deploy 35 min ago" or "deploy: due; last deploy 70 min ago (interval
# 60)" or "deploy: due; none recorded".
deploy_state() {
  ds_why=$(deploy_gate "$@")
  if [ -n "$2" ]; then ds_last="last deploy $(( ($3 - $2) / 60 )) min ago"; else ds_last="none recorded"; fi
  if [ -n "$ds_why" ]; then
    case "$ds_why" in last*) echo "deploy: held, $ds_why" ;; *) echo "deploy: held, $ds_why; $ds_last" ;; esac
  else echo "deploy: due; $ds_last (interval $4)"; fi
}

# deploy_refusal COMMIT STARTED
# One line saying why a second Deploy run for COMMIT is not started, or
# nothing when it may be. STARTED is how many Deploy runs for that commit are
# already running or waiting for a machine (done is what is live, read by
# the caller). A landing starts at most one deploy: a second start for the
# same commit would take a machine to find the work already done, so the
# queue refuses it before it does.
deploy_refusal() {
  case "${2:-0}" in ''|*[!0-9]*|0) return 0 ;; esac
  echo "deploy: not started again, $(printf '%s' "$1" | cut -c1-7) already has a Deploy run waiting or running"
}

# deploy_rush_refusal COMMIT RUSHED STARTED
# One line when COMMIT is the main a rushed landing already started its
# deploy for (RUSHED, queue/rush-levels.sh) and that deploy is still waiting
# or running (STARTED, as deploy_refusal reads it; unreadable counts, since
# the start was seen); nothing otherwise. So the drain's end never starts a
# second deploy for a rushed main, and a rushed deploy that ended without
# making it live is started again, as any such deploy is. Ends 0 either way.
deploy_rush_refusal() {
  [ -n "${1:-}" ] && [ "$1" = "${2:-}" ] || return 0
  [ "${3:-}" != 0 ] || return 0
  echo "deploy: already started for the rushed landing."
}

# deploy_retry_refusal COMMIT TRIES
# One line when COMMIT, landed but not live, already had QUEUE_DEPLOY_TRIES
# (default 3) Deploy runs started for it end without making it live: the
# queue stops starting it by itself and says so each drain, so a deploy that
# keeps failing never takes a machine every ten minutes. Nothing when it may
# start again, or when the tries could not be read (the next drain reads
# them again). Ends 0 either way.
deploy_retry_refusal() {
  case "${2:-}" in ''|*[!0-9]*) return 0 ;; esac
  [ "$2" -ge "${QUEUE_DEPLOY_TRIES:-3}" ] || return 0
  echo "deploy: the last landing is not live after $2 Deploy runs that tried to build it; not started again by itself. Read the last run in Actions, then run Deploy from there, or land a fix."
}
