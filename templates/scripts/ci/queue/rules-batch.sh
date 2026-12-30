#!/bin/sh
# Pure helpers for the batch: its window, folder, order, branch, body and lines.
# Loaded by scripts/ci/batch-lib.sh; nothing here calls git or gh.

# drain_window_until NOW_EPOCH MINUTES: the end of a local drain's
# stand-down window, in UTC. The window is short and renewed each round, so
# a drain that dies holds the scheduled backstop off for one window at most.
drain_window_until() {
  dw_end=$(( $1 + ${2:-25} * 60 ))
  date -u -d "@$dw_end" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$dw_end" +%Y-%m-%dT%H:%M:%SZ
}

# stale_folder_name FOLDER STAMP: where a batch folder git no longer knows
# is moved aside (never deleted), STAMP being YYYY-MM-DD-HHMM.
stale_folder_name() { printf '%s.stale-%s\n' "$1" "$2"; }

# batch_folder_repair FOLDER STAMP: when FOLDER exists but is not a git
# checkout any more, move it aside as stale_folder_name says, print one
# line, and let git forget the worktree it was, so the next
# "git worktree add" makes it afresh. A folder left so once stopped every
# round of a night's drain with "already exists".
batch_folder_repair() {
  [ -e "$1" ] || return 0
  git -C "$1" rev-parse --git-dir >/dev/null 2>&1 && return 0
  bf_to=$(stale_folder_name "$1" "$2")
  mv "$1" "$bf_to" || return 1
  git worktree prune 2>/dev/null || true
  printf 'The batch folder %s was no longer a git checkout; moved it aside to %s and made it afresh.\n' "$1" "$bf_to"
}

# drain_stop_line TIME REASON: the last word of a drain that ended with
# green pull requests it could not batch, as the Queue tab shows it.
drain_stop_line() { printf 'The queue stopped at %s: %s.\n' "$1" "$2"; }

# deploy_refused_message REF: what the queue says when its start of the
# Deploy workflow is refused. A builder saw an agent deploy once and then
# stop with nothing changed on their side, so it names the cause and the
# handle, with the command.
deploy_refused_message() {
  printf '%s\n' "The agent is not allowed to start a deploy here, so nothing was deployed. Add the permission file with node console/cli.js permissions, or run this one command yourself: gh workflow run deploy.yml --ref ${1:-main}"
}

# batch_order ARGS...
# Print the PR numbers in the order given, one per line, with repeats
# dropped and anything that is not a number ignored.
batch_order() {
  seen=" "
  for bo_a in "$@"; do
    case "$bo_a" in ''|*[!0-9]*) continue ;; esac
    case "$seen" in *" $bo_a "*) continue ;; esac
    seen="$seen$bo_a "
    printf '%s\n' "$bo_a"
  done
}

# tests_for_diff PATHS
# PATHS is one changed path per line. Print the unit and component test
# files among them, one per line: anything under tests/ or ending in
# .test.* or .spec.* with a JavaScript or TypeScript extension. Browser
# runs (anything under e2e/, playwright/ or cypress/) are left out; the one
# full CI run covers those.
tests_for_diff() {
  printf '%s\n' "$1" | tr -d '\r' | tr '\\' '/' | awk '
    /^(e2e|playwright|cypress)\// { next }
    /\/(e2e|playwright|cypress)\// { next }
    /\.(test|spec)\.(js|jsx|ts|tsx|mjs|cjs|mts|cts)$/ { print; next }
    /^tests?\/.*\.(js|jsx|ts|tsx|mjs|cjs|mts|cts)$/ { print }
  ' | awk '!seen[$0]++'
}

# batch_branch_name DATE [N]
# "batch-2026-10-03", or "batch-2026-10-03-2" for the second batch of a day.
batch_branch_name() {
  # DAY [N] [STAMP]: with STAMP (the time, HHMMSS) every run gets its own
  # branch, so a leftover branch from an earlier run never makes the push
  # fail as non-fast-forward.
  bb_s=${3:+-$3}
  if [ -n "$2" ] && [ "$2" -gt 1 ] 2>/dev/null; then
    printf 'batch-%s%s-%s\n' "$1" "$bb_s" "$2"
  else
    printf 'batch-%s%s\n' "$1" "$bb_s"
  fi
}

# carried_refs BODY [NUMBER]
# The lines of a pull request body the batch must carry: each issue it
# closes ("Closes #12", "Fixes #12", "Resolves #12", any case) and each spec
# it names ("Spec: specs/004-dashboard"), one per line, in the order found;
# each "Part of #12: what is left" line, whole (#6088); then every line a check reads from the body (Deletes:, Mock:, Parity:,
# Twin:, Design:), whole, under a "From #NUMBER:" line when NUMBER is given.
# The lines stay whole so every check reads the batch as any body; the
# header says whose they are. A batch body without them failed spec-check
# on every src-only batch, left every member's issue open after the merge,
# and failed the delete check for a member that retires a file with its
# reason stated.
carried_refs() {
  printf '%s\n' "$1" | tr -d '\r' | awk -v ks="${QUEUE_CARRY_KEYS:-Deletes Mock Parity Twin Design}" -v num="${2:-}" '
    BEGIN { nk = split(ks, keys, " ") }
    {
      line = $0
      while (match(tolower(line), /(close[sd]?|fix(e[sd])?|resolve[sd]?)[ \t]+#[0-9]+/)) {
        m = substr(line, RSTART, RLENGTH); sub(/^[A-Za-z]+/, "", m); gsub(/[ \t]/, "", m)
        out = "Closes " m; if (!(out in seen)) { seen[out] = 1; print out }
        line = substr(line, RSTART + RLENGTH)
      }
      if (tolower($0) ~ /^[ \t]*part of #[0-9]+:[ \t]*[^ \t]/ && !seen[$0]++) print
      if (match($0, /[Ss]pec:[ \t]*[^ \t]+/)) {
        m = substr($0, RSTART, RLENGTH); sub(/^[Ss]pec:[ \t]*/, "", m)
        out = "Spec: " m; if (!(out in seen)) { seen[out] = 1; print out }
      }
      # A project escape lines ride along whole: a batch whose body
      # lacked a member "Parity:" line failed the member drift guard,
      # 23 batches in one night on one project.
      for (i = 1; i <= nk; i++) {
        if (match($0, "^[ \t]*" keys[i] ":")) {
          out = $0; sub(/^[ \t]+/, "", out); sub(/[ \t]+$/, "", out)
          if (!(out in seen)) { seen[out] = 1; esc[++ne] = out }
        }
      }
    }
    END {
      if (ne && num != "") print "From #" num ":"
      for (i = 1; i <= ne; i++) print esc[i]
    }'
}

# batch_pr_body CARRIED [REFS]
# CARRIED is one line per merged PR: "NUMBER<TAB>TITLE". REFS is what
# carried_refs gathered from every member's body. Print the body of the
# batch PR: one line per carried PR, then every member's Closes and Spec
# lines, so the batch passes spec-check whenever its members did and
# merging it closes their issues as well as the pull requests.
batch_pr_body() {
  printf '%s\n' "$BATCH_MARKER"
  printf 'One integration run for the pull requests below, merged in this order with merge commits. Each keeps its own history; the full suite runs once here.\n\n'
  printf '%s\n' "$1" | awk -F'\t' 'NF >= 1 && $1 != "" { printf "- #%s %s. Closes #%s\n", $1, $2, $1 }'
  if [ -n "$(printf '%s' "$2" | tr -d ' \n\r\t')" ]; then
    printf '\nCarried from the members:\n\n'
    printf '%s\n' "$2" | awk 'NF && !seen[$0]++'
  fi
}

# BATCH_MARKER is the first line of every batch body the queue writes. A batch is known by it AND by the queue's
# own branch (batch-YYYY-..., rush-N-on-...), neither alone (#5616); the author is not checked, the queue pushes
# with the token every agent uses. is_batch_pr REF BODY says "yes" for one; QUEUE_BATCH_JQ is the same rule for
# any gh api --jq on the pull request list: prepend it, then select(is_batch), is_rush or is_queue_pr.
BATCH_MARKER='<!-- merge-queue:batch -->'
QUEUE_BATCH_JQ='def is_batch: ((.head.ref // "") | test("^batch-[0-9]{4}-")) and ((.body // "") | (contains("<!-- merge-queue:batch -->") or startswith("One integration run for the pull requests below"))); def is_rush: ((.head.ref // "") | test("^rush-[0-9]+-on-")) and ((.body // "") | contains("<!-- merge-queue:rush -->")); def is_queue_pr: is_batch or is_rush; '
is_batch_pr() {
  case "$1" in batch-[0-9][0-9][0-9][0-9]-*) case "$2" in *"$BATCH_MARKER"*|"One integration run for the pull requests below"*) echo yes ;; esac ;; esac
  return 0
}

# batch_line NUMBER OUTCOME [WHY]
# The one line printed per PR: "#12 merged into the batch", "#13 dropped:
# conflicts with main", "#14 merged serially".
batch_line() {
  if [ -n "$3" ]; then
    printf '#%s %s: %s\n' "$1" "$2" "$3"
  else
    printf '#%s %s\n' "$1" "$2"
  fi
}

# clash_rounds RECORD LEFT_OUT NOW: the queue's record of changes left out
# for a clash, "number\trounds\tsince" per line, after one more round. A
# change left out again keeps its first time and counts one more round; one
# left out for the first time starts at 1 with NOW; one not left out this
# round leaves the record, since its rounds count only in a row. LEFT_OUT is
# the numbers left out this round, space separated; NOW an ISO time, UTC.
clash_rounds() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v left=" $2 " -v now="$3" '
    NF >= 3 && $1 != "" { r[$1] = $2 + 0; s[$1] = $3 }
    END {
      n = split(left, l, " ")
      for (i = 1; i <= n; i++) {
        p = l[i]; if (p == "" || (p in done)) continue; done[p] = 1
        if (p in r) printf "%s\t%d\t%s\n", p, r[p] + 1, s[p]
        else printf "%s\t1\t%s\n", p, now
      }
    }'
}

# clash_with_rounds CLASHES RECORD: each line of the clashes file
# ("leftOut\twith\ttitle\tfiles\twhy") with its rounds and since from the
# record added as the sixth and seventh fields; a line the record does not
# name is left as it is.
clash_with_rounds() {
  printf '%s\n' "$1" | tr -d '\r' | CWR_REC=$(printf '%s' "$2" | tr -d '\r') awk -F'\t' '
    BEGIN { n = split(ENVIRON["CWR_REC"], lines, "\n"); for (i = 1; i <= n; i++) { split(lines[i], f, "\t"); if (f[1] != "") { r[f[1]] = f[2]; s[f[1]] = f[3] } } }
    NF == 0 { next }
    { line = $1 "\t" $2 "\t" $3 "\t" $4 "\t" $5; if ($1 in r) line = line "\t" r[$1] "\t" s[$1]; print line }'
}

# batch_halves MEMBERS...
# A red batch finds its member by halving, not by running each alone: print
# the first half of the members on one line (the larger half when the count
# is odd), then the second half on the next, numbers separated by spaces.
# With one member there is nothing to halve: the first line is that member
# and the second is empty.
batch_halves() {
  bh_n=$#; bh_first=$(( (bh_n + 1) / 2 )); bh_a=""; bh_b=""; bh_i=0
  for bh_m in "$@"; do
    bh_i=$((bh_i + 1))
    if [ "$bh_i" -le "$bh_first" ]; then bh_a="${bh_a:+$bh_a }$bh_m"; else bh_b="${bh_b:+$bh_b }$bh_m"; fi
  done
  printf '%s\n%s\n' "$bh_a" "$bh_b"
}

# halving_next RESULT FIRST SECOND
# What to do after a half's one full run. RESULT is the word the half that
# was re-run came back with (green or red); FIRST is the half that was run
# and SECOND the other. Prints "culprit N" when a red half is a single pull
# request, "again <members>" when a red half still holds several (run it
# halved), and "other <members>" when the run half was green (the red one is
# in the other half: halve that).
halving_next() {
  case "$1" in
    red) case "$2" in *" "*) printf 'again %s\n' "$2" ;; *) printf 'culprit %s\n' "$2" ;; esac ;;
    *) case "$3" in *" "*) printf 'other %s\n' "$3" ;; *) printf 'culprit %s\n' "$3" ;; esac ;;
  esac
}

# halving_say PR WHERE [WITH]: the one line a member dropped by halving gets, with
# the failing test named when it is known, and the changes it was red with (#6919).
halving_say() {
  printf '#%s was dropped from the batch: the full run went red with it and green without it%s.%s It lands in a later batch once a new push fixes it, or, if the clash was with another change, once that one has landed.\n' "$1" "${2:+ ($2)}" "${3:+ It went red together with $3.}"
}

# batch_cancel_step ROLLUP TRIES LIMIT: what the batch does about a run that
# did not pass. ROLLUP is rest_rollup_named's own word for the required
# check ("cancelled" is a pure stoppage, nothing of the batch's content
# failed: a job cancelled after one of its own steps failed already reads
# as the failure it is, so ROLLUP is never "cancelled" for one). "retry"
# while it is cancelled and TRIES (so far) has not reached LIMIT (default
# 2): re-run it and wait again. "stopped" once TRIES has reached LIMIT and
# it is still only cancelled, nothing ever having failed: not a failed
# batch, so the caller closes it honestly and does not halve hunting a
# culprit that was never there. "done" otherwise (a real failure, which the
# caller's own halving handles, or green already, which the caller never
# asks this for).
batch_cancel_step() {
  [ "${1:-}" = cancelled ] || { echo done; return 0; }
  if [ "${2:-0}" -lt "${3:-2}" ]; then echo retry; else echo stopped; fi
}

# batch_closed_say CHECKS [SUMMARY]: the comment a batch pull request gets when
# it is closed without merging. CHECKS is "name<TAB>outcome" per check run (the
# outcomes check_lines gives: a cancelled job whose own step failed already
# reads as failure). A real failure names its jobs; a run that was only
# stopped says so and never says "not green", since nothing was wrong with it. STATES (the head's commit statuses, line_statuses) names
# the parts that failed on the line; "not finished in time" is said only with LIMIT, the minutes the wait really had.
batch_closed_say() {
  bc_failed=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v sum="${2:-CI passed}" 'NF >= 2 && $1 != sum && tolower($2) ~ /failure|timed_out|startup_failure/ { printf "%s%s", (n++ ? ", " : ""), $1 }')
  bc_line=""; ! command -v line_failed_parts >/dev/null 2>&1 || bc_line=$(line_failed_parts "${3:-}"); bc_unrun=0; [ -z "$bc_line" ] || ! command -v line_unrun_count >/dev/null 2>&1 || bc_unrun=$(line_unrun_count "${3:-}") # on the line the parts are statuses, not check runs (#4846)
  if [ -n "$bc_failed" ]; then
    printf "The batch's CI failed in: %s. Nothing merged; closed so the next batch starts clean. The member pull requests are untouched.\n" "$bc_failed"
  elif [ -n "$bc_line" ]; then printf "The batch failed in SipNShip's line: %s.%s Nothing merged; closed so the next batch starts clean. The member pull requests are untouched.\n" "$bc_line" "$([ "${bc_unrun:-0}" -gt 0 ] && printf ' %s more did not run.' "$bc_unrun")"
  elif printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 != "" && tolower($2) ~ /cancel/ { f = 1 } END { exit !f }'; then
    printf "The batch's checks were stopped before they finished, even after one re-run, and no check failed. Nothing merged; closed so the next batch starts clean. The member pull requests are untouched.\n"
  else
    printf "The batch's checks %s. Nothing merged; closed so the next batch starts clean. The member pull requests are untouched.\n" "$([ -n "${4:-}" ] && echo "did not finish within $4 minutes" || echo "did not pass, though no failing part could be read")"
  fi
}

# batch_closed_lines MEMBERS [OUT WHY]: one fate line for each change a closed batch carried, so the drain names the real
# reason (#3093): OUT, the change that closed it (batch_members_open), is left out for its own reason WHY.
batch_closed_lines() {
  for bc_pr in $(printf '%s' "$1" | cut -f1); do case "$bc_pr" in "${2:-none}") batch_line "$bc_pr" "left out" "${3:-it changed after the batch was put together}" ;; *) batch_line "$bc_pr" "left for later" "the batch was closed before it could be merged, because a pull request in it changed meanwhile; it is built into the next batch" ;; esac; done
}

# gather_step PENDING FIRST NOW [WINDOW]: whether a batch still takes changes
# (spec 009, "A change's slow tests run once, in its batch"). PENDING is how
# many open changes are still in their quick checks; FIRST is the second the
# first member joined; NOW is the second it is read; WINDOW defaults to 300
# (five minutes). "wait" while a change is still in its quick checks and the
# window has not passed; "start" otherwise: the full run begins when no change
# is still in its quick checks, or five minutes after the first member joined,
# whichever comes first.
gather_step() {
  if [ "${1:-0}" -le 0 ]; then echo start; return 0; fi
  if [ $(( ${3:-0} - ${2:-0} )) -ge "${4:-300}" ]; then echo start; else echo wait; fi
}

# gather_late CANDIDATES HAVE: the changes that turned ready since the batch
# was cut. Both are lists of numbers (spaces or newlines); prints each
# candidate not in HAVE, one per line, in number order.
gather_late() {
  printf '%s\n' $1 | awk -v have=" $(printf '%s ' $2 | tr '\n' ' ')" 'NF && index(have, " " $1 " ") == 0 { print $1 }' | sort -n
}

# gather_row COUNT STARTED: the plain words for the batch's row once its run
# has really started: how many changes are in it and when it began (STARTED
# is a clock time such as "2:14 PM").
gather_row() {
  printf 'Full run started at %s with %s %s in it\n' "$2" "$1" "$([ "$1" = 1 ] && echo change || echo changes)"
}
