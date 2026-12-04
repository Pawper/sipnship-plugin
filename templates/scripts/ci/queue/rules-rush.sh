#!/bin/sh
# Pure rules for the three ways to rush (spec 009, "Three ways to rush"; the words are core's rush-levels.ts).
# Loaded by queue/rules-requests.sh. Nothing here calls git or gh; every function ends 0, on empty input too,
# because the queue calls them as x=$(f ...) under set -e.
#   Land next: into the next batch, at its front, with whatever else is ready.
#   Land now on one change: alone, as before (queue/rush.sh).
#   Land now on several: one batch of only them, with one full run.

# rush_next_order LINES DONE: the land-next pull requests, one a line, in the order asked, each once. LINES is
# requests_open's "id<TAB>kind<TAB>pr<TAB>by<TAB>reason"; DONE the request ids already answered.
rush_next_order() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v done=" $(printf '%s' "$2" | tr '\n' ' ') " '
    $2 == "land-next" && $3 != "" && index(done, " " $1 " ") == 0 && !seen[$3]++ { print $3 }'
}

# rush_count LIST: how many numbers LIST holds, 0 for none.
rush_count() { printf '%s\n' $1 | awk 'NF { c++ } END { print c + 0 }'; }

# rush_front PICK FIRST: PICK (a number a line) with those of FIRST it holds moved to its front in FIRST's order;
# the rest keep theirs. With nothing in FIRST, PICK as it was.
rush_front() {
  printf '%s\n' $1 | awk -v first="$(printf '%s ' $2)" '
    BEGIN { n = split(first, f, " ") }
    NF { rows[++m] = $1; have[$1] = 1 }
    END { for (i = 1; i <= n; i++) if (f[i] != "" && have[f[i]] && !put[f[i]]++) print f[i]
          for (i = 1; i <= m; i++) if (!put[rows[i]]++) print rows[i] }'
}

# rush_only_of PICK LIST: the numbers of PICK that LIST holds, in LIST's order.
rush_only_of() { rush_front "$1" "$2" | awk -v keep=" $(printf '%s ' $2)" 'NF && index(keep, " " $1 " ")'; }

# rush_group_step OPEN LIST SINCE NOW [MINUTES]: Land now on several waits for every one of them that is still in
# its checks, so they land together: "wait" while one is (a row of OPEN with the rollup pending and no clash) and
# fewer than MINUTES (default 20) have passed since SINCE, the first press; "go" otherwise, and always with fewer
# than two. OPEN is the drain's rows "pr<TAB>draft<TAB>mergeable<TAB>rollup<TAB>base".
rush_group_step() {
  if [ "$(rush_count "$2")" -lt 2 ]; then echo go; return 0; fi
  rgs_pending=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v l=" $(printf '%s ' $2)" 'NF >= 4 && index(l, " " $1 " ") && $4 == "pending" && $3 != "CONFLICTING" { c++ } END { print c + 0 }')
  if [ "$rgs_pending" -gt 0 ] && [ -n "${3:-}" ] && [ -n "${4:-}" ] && [ $(( $4 - $3 )) -lt $(( ${5:-20} * 60 )) ]; then echo wait; else echo go; fi
}

# rush_paused_ref PR RUN EPOCH FOR: the ref that remembers one paused run on GitHub, so a queue on another machine
# or a later run starts it again: queue/paused-PR-RUN-EPOCH-for-FOR.
rush_paused_ref() { printf 'queue/paused-%s-%s-%s-for-%s\n' "$1" "$2" "$3" "$4"; }

# rush_paused_rows REFS: the pause records read back from GitHub's refs, one "pr<TAB>run<TAB>epoch<TAB>head<TAB>for"
# a line (the rush.paused shape). REFS is a ref a line, with the commit it points at after a tab when known: the
# paused head; "-" when not known, never an empty column, which a tab-separated read would close up. Anything
# else is left out. A pause kept for a batch's run (queue/turn.sh) ends "-for-BATCH-batch", and its row has a sixth
# column, "batch".
rush_paused_rows() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '{ r = $1; sub(/^refs\//, "", r) } r ~ /^queue\/paused-[0-9]+-[0-9]+-[0-9]+-for-[0-9]+(-batch)?$/ {
    sub(/^queue\/paused-/, "", r); split(r, f, "-"); printf "%s\t%s\t%s\t%s\t%s%s\n", f[1], f[2], f[3], ($2 != "" ? $2 : "-"), f[5], (f[6] == "batch" ? "\tbatch" : "") }'
}

# rush_since_rows REFS: when each rushed change was first asked for, read back from the refs
# queue/rush-since-PR-EPOCH, one "pr<TAB>epoch" a line, the earliest for each. The marks outlive a run and a resume,
# so the 20-minute gather and the 60-minute bound count from the request, never from the run.
rush_since_rows() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '{ r = $1; sub(/^refs\//, "", r) } r ~ /^queue\/rush-since-[0-9]+-[0-9]+$/ {
    sub(/^queue\/rush-since-/, "", r); split(r, f, "-"); if (!(f[1] in e) || f[2] + 0 < e[f[1]] + 0) e[f[1]] = f[2] }
    END { for (p in e) printf "%s\t%s\n", p, e[p] }' | sort -n
}

# rush_waiting_count ROWS NOW [SECONDS]: how many check runs wait for a machine. ROWS is "status<TAB>started epoch"
# a line. Only a queued one older than SECONDS (60) counts: every new run, and every stage behind a "needs:", is
# queued for a moment, and that is no reason to pause anyone.
rush_waiting_count() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="${2:-0}" -v age="${3:-60}" '$1 == "queued" && $2 ~ /^[0-9]+$/ && now - $2 > age { c++ } END { print c + 0 }'
}

# rush_idle_count RUNNERS: how many online machines have no job. RUNNERS is "name<TAB>status<TAB>busy" a line.
rush_idle_count() { printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$2 == "online" && $3 == "false" { c++ } END { print c + 0 }'; }

# rush_deploy_step STATUS CREATED NOW: what the deploy of a rushed landing means for the pauses. "wait" while it is
# queued for a machine past a minute; "end" once it has a machine (in_progress) or has ended, or when no run is
# listed five minutes after it was asked for; "hold" otherwise. A deploy pending or waiting behind another in its
# concurrency group waits for that deploy, not for a machine, so it pauses no one.
rush_deploy_step() {
  case "${1:-}" in
    queued) if [ -n "${2:-}" ] && [ $(( ${3:-0} - ${2:-0} )) -gt 60 ]; then echo wait; else echo hold; fi ;;
    in_progress|completed) echo end ;;
    pending|waiting|requested) echo hold ;;
    *) if [ -n "${2:-}" ] && [ $(( ${3:-0} - ${2:-0} )) -gt 300 ]; then echo end; else echo hold; fi ;;
  esac
}

# rush_resume_step LANDNOW NEXT_STANDING DEPLOY_WAITING NEED: what the tick does with the paused checks. "pause"
# while something rushed needs a machine (NEED); "keep" while a rushed change still stands (Land now, or a Land
# next not yet landed and not overdue) or the deploy of a rushed landing waits; "resume" once nothing rushed is left.
rush_resume_step() {
  if [ -n "$(printf '%s' "${4:-}" | tr -d ' \n')" ]; then echo pause; return 0; fi
  if [ -n "$(printf '%s%s%s' "${1:-}" "${2:-}" "${3:-}" | tr -d ' \n')" ]; then echo keep; return 0; fi
  echo resume
}

# rush_paused_say PR RUN FOR WHAT: the log's line for one pause.
rush_paused_say() { printf "rush: paused #%s's checks (run %s) for the rushed change #%s, %s; they start again by themselves once it has landed.\n" "$1" "$2" "$3" "${4:-which goes first}"; }

# rush_resumed_say PR FOR [KIND RUN]: the log's line for one restart; KIND "batch" when it waited for batch FOR.
rush_resumed_say() {
  if [ "${3:-}" = batch ]; then printf 'started again after batch #%s: #%s (run %s), now the batch has landed or been closed.\n' "$2" "$1" "${4:-}"
  elif [ -n "${2:-}" ]; then printf "rush: started #%s's paused checks again; #%s, the rushed change they were paused for, has landed or let go.\n" "$1" "$2"
  else printf "rush: started #%s's paused checks again, now the rush has landed.\n" "$1"; fi
}
