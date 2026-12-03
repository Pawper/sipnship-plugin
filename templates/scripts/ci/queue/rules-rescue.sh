#!/bin/sh
# Pure rules for the drain's rescue of builds that were placed on a machine
# that went offline. A queued job never moves, so a run whose job waits past
# the builder's wait limit with nowhere to run is cancelled and started
# again, and its place job chooses afresh. Loaded by scripts/ci/batch-lib.sh
# after rules-place.sh; nothing here calls git or gh. Tested with one
# fixture a case in tests/fixtures/rescue/.

# rescue_on ORDER: "yes" when the order (rules-place.sh) has more than one
# place and a wait limit, so a stuck run has somewhere else to go. "My
# machines only", or "as long as it takes", is never rescued.
rescue_on() {
  ro_order=$(places_get "$1" order)
  ro_wait=$(places_get "$1" wait)
  case "$ro_order:$ro_wait" in
    *,*:none|*,*:) echo no ;;
    *,*:*) echo yes ;;
    *) echo no ;;
  esac
}

# rescue_runs ORDER JOBS RUNNERS NOW
# The runs to start again, one line each: "restart RUN PLACE REASON".
# JOBS is one job a line, "run<TAB>attempt<TAB>name<TAB>status<TAB>labels<TAB>created"
# (created in epoch seconds); RUNNERS is "status<TAB>busy<TAB>labels" a runner.
# A run is rescued when:
#   - it was placed: it has a job named "place" (or "place / ..."), finished;
#   - it has not been started three times already (a build no place can
#     take waits, it does not go round);
#   - one of its jobs has been queued longer than the wait limit, and
#       on your machines' labels, no online runner carries them all
#         (REASON "offline": the machine went off after the job was placed);
#       on a hosted place's label, that place is in the order
#         (REASON "stuck": it left the job waiting, as a provider out of
#         credit may; the drain then passes it over for an hour).
# A job merely queued while a runner with its labels is online is left alone:
# the runner will take it.
rescue_runs() {
  { place_providers | sed 's/^/P\t/'; printf '%s\n' "$3" | tr -d '\r' | sed 's/^/R\t/'; printf '%s\n' "$2" | tr -d '\r' | sed 's/^/J\t/'; } \
  | awk -F'\t' -v order="$1" -v now="$4" '
    function tok(k,   n, a, i, v) { v = ""; n = split(order, a, " "); for (i = 1; i <= n; i++) if (index(a[i], k "=") == 1) v = substr(a[i], length(k) + 2); return v }
    function has(list, x,   n, a, i) { n = split(list, a, ","); for (i = 1; i <= n; i++) if (tolower(a[i]) == tolower(x)) return 1; return 0 } # as GitHub matches labels: without regard to case (#3742)
    function served(labels,   n, w, i, j, ok) {
      n = split(labels, w, ",")
      for (j = 1; j <= nr; j++) {
        if (rs[j] != "online") continue
        ok = 1; for (i = 1; i <= n; i++) if (w[i] != "" && !has(rl[j], w[i])) ok = 0
        if (ok) return 1
      }
      return 0
    }
    $1 == "P" { for (i = 4; i <= 6; i++) if ($i != "-") hosted[$i] = $2; next }
    $1 == "R" && NF >= 4 { nr++; rs[nr] = $2; rl[nr] = $4; next }
    $1 == "J" && NF >= 7 {
      run = $2
      if (!(run in seen)) { seen[run] = 1; runs[++nruns] = run }
      attempt[run] = $3 + 0
      if (($4 == "place" || index($4, "place / ") == 1) && $5 == "completed") placed[run] = 1
      if ($5 != "queued" || (run in why)) next
      if (limit == "") { limit = tok("wait") }
      if (limit == "" || limit == "none" || (now - $7) / 60 <= limit + 0) next
      if ($6 in hosted) {
        if (has(tok("order"), hosted[$6])) { why[run] = "stuck"; where[run] = hosted[$6] }
      } else if (!served($6)) { why[run] = "offline"; where[run] = "own" }
    }
    END {
      for (i = 1; i <= nruns; i++) {
        r = runs[i]
        if ((r in why) && (r in placed) && attempt[r] < 3) printf "restart %s %s %s\n", r, where[r], why[r]
      }
    }'
}

# rescue_skip REFUSED PLACE NOW: the new value of SIPNSHIP_PLACE_REFUSED
# once PLACE left a job waiting: "refused.PLACE=NOW", beside the other
# places' marks still inside their hour; older marks are dropped.
rescue_skip() {
  printf '%s\n' "$1" | tr ' ' '\n' | awk -v p="$2" -v now="$3" '
    index($0, "refused.") == 1 {
      split(substr($0, 9), kv, "=")
      if (kv[1] != p && now - kv[2] < 3600) out = out (out == "" ? "" : " ") $0
    }
    END { print out (out == "" ? "" : " ") "refused." p "=" now }'
}

# rescue_words PLACE REASON: the one calm line the drain writes when it
# starts a run again.
rescue_words() {
  case "$2" in
    offline) echo "Your machine went offline while this build waited for it, so it was started again to find another place." ;;
    *) echo "$(place_name "$1") left this build waiting past your wait limit, so it was started again elsewhere, and $(place_name "$1") is passed over for an hour." ;;
  esac
}

# unserved_labels JOBS RUNNERS
# A batch's jobs can ask for a kind of machine none of yours is: the change
# under test alters which label a build asks for, and the queue that would
# hand the label out is in the same change. Prints the labels (comma list) of
# the first queued job on your own machines (its labels include self-hosted)
# that no online runner carries all of, or nothing. JOBS is
# "name<TAB>status<TAB>labels" a job; RUNNERS is "status<TAB>busy<TAB>labels".
# A job already running means the batch has machines, so nothing is said.
unserved_labels() {
  { printf '%s\n' "$2" | tr -d '\r' | sed 's/^/R\t/'; printf '%s\n' "$1" | tr -d '\r' | sed 's/^/J\t/'; } \
  | awk -F'\t' '
    function has(list, x,   n, a, i) { n = split(list, a, ","); for (i = 1; i <= n; i++) if (tolower(a[i]) == tolower(x)) return 1; return 0 } # as GitHub matches labels: without regard to case (#3742)
    function served(labels,   n, w, i, j, ok) {
      n = split(labels, w, ",")
      for (j = 1; j <= nr; j++) {
        if (rs[j] != "online") continue
        ok = 1; for (i = 1; i <= n; i++) if (w[i] != "" && !has(rl[j], w[i])) ok = 0
        if (ok) return 1
      }
      return 0
    }
    $1 == "R" && NF >= 4 { nr++; rs[nr] = $2; rl[nr] = $4; next }
    $1 == "J" && NF >= 4 {
      if ($3 == "in_progress") running = 1
      if ($3 == "queued" && has($4, "self-hosted") && !served($4) && first == "") first = $4
    }
    END { if (!running && first != "") print first }'
}

# unserved_words LABELS: the one calm line the queue writes when it takes a
# batch apart for it.
unserved_words() {
  printf 'This batch asks for a kind of machine none of yours is (%s), so its checks could never start. It was taken apart, and the changes in it are tried again one at a time.\n' "$1"
}

# A part of main's own check runs for hours and nobody is told (#3092).
# Friday 2026-11-27, 1:07 AM: one matrix job of the hourly gate hung and ran
# to its 180-minute job limit; the suite's own timings (tests/parts-lib.sh,
# plugin's own suite) only ever warn once a block *returns*, so a block that
# hangs inside its own body trips nothing until that outer limit, the same
# one every part shares alike however long it usually takes. Three hours on
# one of five machines, said nowhere a builder looks, ended by nothing
# sooner. The rules below give each part its own limit instead: three times
# its own measured length, from classes.txt's "!length" line (main's own
# recent run, kept current by hand, scripts/ci/parts-order-check.sh), never
# one fixed number a slow machine would trip. queue/rescue.sh's
# main_overrun_rescue reads these and acts on the answer.

# part_minutes NAME RULES: the measured length of test part NAME, in whole
# minutes (rounded up), from classes.txt's own "!length" line. Nothing for a
# name classes.txt does not measure (main's "gate" and "full" jobs, which
# have no part of their own to compare against).
part_minutes() {
  pm_s=$(printf '%s\n' "$2" | tr -d '\r' | awk -v p="$1" '
    { sub(/#.*/, "") } $1 == "!length" {
      for (i = 2; i <= NF; i++) { e = index($i, "="); if (e > 0 && substr($i, 1, e - 1) == p) print substr($i, e + 1) }
    }')
  case "$pm_s" in ''|*[!0-9]*) return 0 ;; esac
  echo $(( (pm_s + 59) / 60 ))
}

# overrun_part NAME: the classes.txt part name inside a matrix job's own
# display name ("tests (queue-console)" -> "queue-console"), or nothing for
# a job with no matrix part of its own.
overrun_part() {
  case "$1" in *" ("*")") printf '%s\n' "$1" | sed -n 's/.*(\(.*\))$/\1/p' ;; esac
}

# overrun_candidates JOBS NOW RULES
# JOBS is one job still running on main's own check, a line each: "run<TAB>
# job<TAB>name<TAB>started_epoch". Print "run<TAB>job<TAB>name<TAB>minutes
# <TAB>usual" for a job that has run more than three times its own measured
# length (part_minutes); a job classes.txt does not measure is left alone.
overrun_candidates() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="$2" 'NF >= 4 && $4 + 0 > 0 { printf "%s\t%s\t%s\t%d\n", $1, $2, $3, int((now - $4) / 60) }' \
  | while IFS="$(printf '\t')" read -r oc_run oc_job oc_name oc_min; do
      [ -n "$oc_run" ] || continue
      oc_part=$(overrun_part "$oc_name")
      [ -n "$oc_part" ] || continue
      oc_usual=$(part_minutes "$oc_part" "$3")
      [ -n "$oc_usual" ] || continue
      [ "$oc_min" -gt $(( oc_usual * 3 )) ] || continue
      printf '%s\t%s\t%s\t%s\t%s\n' "$oc_run" "$oc_job" "$oc_name" "$oc_min" "$oc_usual"
    done
}

# overrun_say NAME MINUTES USUAL: the one line said, on the drain and the
# Queue tab, when a part of main's own check is cancelled and started again
# for running past three times its usual length.
overrun_say() {
  printf 'The %s part of the check on main has run %s minutes, more than three times its usual %s; cancelled and started again, so it does not hold the check on main for hours.\n' "$1" "$2" "$3"
}
