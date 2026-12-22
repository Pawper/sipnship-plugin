# Pure parts of main's full runs piling up (#4002). Only a landing's own run of
# main (a workflow_dispatch run on main) is ever touched. No network.
# In-flight lines, the other runs of main that wait or run, one tab-separated
# line each: id, sha, status, created-epoch, event, gate (yes when the run's
# gate job is not skipped), tests (yes when it has a tests job that is not
# skipped and has not finished).

# cover_decide SHA CREATED INFLIGHT: "skip: <why>" when BOTH a newer landing's
# run (another commit, created after this one, gate not skipped) is in line AND
# tests of main are in line or running in another run (one in progress with a
# tests job not skipped and not finished); "run" otherwise, and "run" for any
# read that came back empty. The newest run never stands aside, and a run that
# reaches a machine while no run of main is in progress with tests goes ahead, so steady
# landings cannot leave main with no full run.
cover_decide() {
  [ -n "$1" ] && [ -n "$2" ] || { echo run; return; }
  cd_v=$(printf '%s\n' "$3" | tr -d '\r' | awk -F '\t' -v sha="$1" -v c="$2" '
    NF >= 7 && $1 != "" {
      if ($5 == "workflow_dispatch" && $6 == "yes" && $2 != sha && $4 != "" && $4 + 0 > c + 0) newer = 1
      if ($3 == "in_progress" && $7 == "yes") going = 1
    }
    END { print (newer && going) ? "skip" : "run" }')
  if [ "$cd_v" = skip ]; then echo "skip: a newer check of main is in line and proves this landing too"; else echo run; fi
}

# landing_subjects LINES: one title per landing, newest first as given, from
# main's commits (newest first, "subject", "subject<TAB>title" or
# "subject<TAB>title<TAB>1" per line, the 1 saying the commit is on main's own
# line: the head and its first parents). A squash landing ends in (#N) and the
# queue's bracketed tag, both left off. A change landed by hand through the
# GitHub button has (#N) alone and counts only when marked 1: a batch member's
# own commit ends in its issue's number, looks the same, and is not on main's
# own line, so with no mark it is not a landing. A batch's merge
# ("Merge pull request #N from owner/batch-...") is said as "a batch of N
# changes", N the members merged into that branch ("Merge PR #N into
# batch-...: title"); every other commit (a member's own, a sync merge) is not
# a landing. Any other pull request merge says its own title, when it has one.
landing_subjects() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F '\t' '
    { subj[NR] = $1; ttl[NR] = $2; own[NR] = $3 }
    END {
      for (i = 1; i <= NR; i++) if (match(subj[i], /^Merge PR #[0-9]+ into [^:]+:/)) {
        b = substr(subj[i], RSTART, RLENGTH); sub(/^Merge PR #[0-9]+ into /, "", b); sub(/:$/, "", b); members[b]++
      }
      for (i = 1; i <= NR; i++) {
        s = subj[i]
        if (s ~ /^Merge pull request #[0-9]+ from /) {
          b = s; sub(/^Merge pull request #[0-9]+ from [^\/]*\//, "", b)
          if (b ~ /^batch-/) {
            n = members[b] + 0
            if (n == 1) print "a batch of 1 change"; else if (n > 1) print "a batch of " n " changes"; else print "a batch of changes"
            continue
          }
          print (ttl[i] != "" ? ttl[i] : "a merged change"); continue
        }
        if (s ~ /\(#[0-9]+\)( *\[[^]]*\])+ *$/) { sub(/ *\(#[0-9]+\)( *\[[^]]*\])* *$/, "", s); if (s != "") print s; continue }
        # A change landed by hand through the GitHub button carries no tag: it is a landing when it is on the own line of main.
        if (own[i] == 1 && s ~ /\(#[0-9]+\) *$/) { sub(/ *\(#[0-9]+\) *$/, "", s); if (s != "") print s }
      }
    }'
}

# main_covers_said SUBJECTS: the Queue tab's line for main's waiting check,
# naming the landings it covers (five at most, then "and N more"); nothing when
# none are known.
main_covers_said() {
  mc_n=$(printf '%s\n' "$1" | awk 'NF' | wc -l | tr -d ' ')
  [ "${mc_n:-0}" -gt 0 ] || return 0
  mc_list=$(printf '%s\n' "$1" | awk 'NF' | head -n 5 | paste -sd ';' - | sed 's/;/; /g')
  [ "$mc_n" -le 5 ] || mc_list="$mc_list; and $((mc_n - 5)) more"
  if [ "$mc_n" -eq 1 ]; then echo "The next full check of main is waiting and covers the landing: $mc_list."
  else echo "The next full check of main is waiting and covers $mc_n landings, newest first: $mc_list."; fi
}

# red_landings_note SUBJECTS: the lines a red-main comment adds so standing
# aside costs nothing in finding the cause: every landing since the last green
# full run, newest first.
red_landings_note() {
  rl=$(printf '%s\n' "$1" | awk 'NF')
  [ -n "$rl" ] || return 0
  printf 'Landed since the last green full run, newest first:\n'
  printf '%s\n' "$rl" | sed 's/^/- /'
}

# main_covers_for MAIN_RUNS GATE_SH [DIR NOW MAIN_SHA]: the Queue tab's line for main's
# check when a landing's own run (workflow_dispatch) of main is waiting in
# MAIN_RUNS (rows of "id main status event epoch"); the hourly run covers none.
# Nothing otherwise. With DIR and NOW (epoch seconds) the landings read is kept
# in DIR for a minute, so a drain reads it once however often it publishes.
main_covers_for() {
  printf '%s\n' "$1" | awk -F '\t' '$4 == "workflow_dispatch" { f = 1 } END { exit !f }' || return 0
  mcf_f="${3:-}/main-landings.cache"
  if [ -n "${3:-}" ] && [ -n "${4:-}" ] && [ -f "$mcf_f" ] && { [ -z "${5:-}" ] || [ "$(cat "$3/main-landings.sha" 2>/dev/null)" = "$5" ]; }; then
    mcf_at=$(sed -n 1p "$mcf_f" 2>/dev/null)
    case "$mcf_at" in ''|*[!0-9]*) ;; *)
      if [ "$(( $4 - mcf_at ))" -ge 0 ] && [ "$(( $4 - mcf_at ))" -lt 60 ]; then main_covers_or_all "$(sed 1d "$mcf_f")"; return 0; fi ;;
    esac
  fi
  # A read that named nothing is not made again while main's head is the same, for ten minutes (#5431): its answer was the same each time.
  mcf_k="${3:-}/main-landings.empty"
  if [ -n "${3:-}" ] && [ -n "${4:-}" ] && [ -n "${5:-}" ] && [ -f "$mcf_k" ] && [ "$(sed -n 1p "$mcf_k" 2>/dev/null)" = "$5" ]; then
    mcf_at=$(sed -n 2p "$mcf_k" 2>/dev/null); case "$mcf_at" in ''|*[!0-9]*) ;; *) if [ "$(( $4 - mcf_at ))" -ge 0 ] && [ "$(( $4 - mcf_at ))" -lt 600 ]; then main_covers_or_all ""; return 0; fi ;; esac
  fi
  mcf_l=$(sh "$2" landings 2>/dev/null)
  if [ -n "${3:-}" ] && [ -n "${4:-}" ] && [ -n "${5:-}" ]; then if [ -z "$mcf_l" ]; then printf '%s\n%s\n' "$5" "$4" > "$mcf_k" 2>/dev/null || true; else rm -f "$mcf_k" 2>/dev/null || true; fi; fi
  if [ -n "${3:-}" ] && [ -n "${4:-}" ]; then { mkdir -p "$3" && printf '%s\n%s\n' "$4" "$mcf_l" > "$mcf_f" && printf '%s\n' "${5:-}" > "$3/main-landings.sha"; } 2>/dev/null || true; fi
  main_covers_or_all "$mcf_l"
}

# main_covers_or_all SUBJECTS: the line main_covers_said gives; when no landing
# can be named (the stretch is long or a read failed) the plain line that stays
# true, so the Queue tab never goes silent while a landing's check waits.
main_covers_or_all() {
  mca=$(main_covers_said "$1")
  if [ -n "$mca" ]; then printf '%s\n' "$mca"; else echo "The next full check of main is waiting and covers every landing since the last green check."; fi
}
