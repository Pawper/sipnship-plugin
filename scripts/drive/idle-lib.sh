#!/bin/sh
# An In progress issue with no agent, no open pull request and no commit on its branch is free to pick up again, never read
# as running (#2267). An agent that found nothing left to build once left an issue In progress for eight hours; the plan
# took it for a running unit and held what shared its files. Pure: text in, text out. Sourced by plan.sh.

# idle_in_progress FACTS PULLS BRANCHES NOW UNITS [GRACE [STARTED]]
# FACTS are board-now's lines; PULLS the plan's pull lines (NUMBER<TAB>HELD<TAB>CLOSES); BRANCHES "EPOCH<TAB>REF" for each
# branch's newest commit; NOW epoch seconds; UNITS the started round's units ("PR<TAB>ISSUES"), whose issues an agent was
# sent to. GRACE (default 900 seconds) is how long a freshly started issue has before its first branch or pull request:
# one touched more recently than that is still starting. STARTED is the epoch the round was started (round-state-lib's
# started_at); a unit's issue is given the same grace from STARTED, not forever: a unit is running only while it has
# evidence, and the grace covers only a unit just started, before its first branch or pull request can show (#2451).
# With no STARTED given (an older caller) a unit's issue is left alone, as before. Prints the numbers, one a line.
# stale-lib.sh is sourced first, as plan.sh does: its ISO_EPOCH_AWK reads an issue's time with no process (#5188).
idle_in_progress() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v pulls="$2" -v branches="$3" -v now="$4" -v units="$5" -v grace="${6:-900}" -v started="${7:-}" "$ISO_EPOCH_AWK"'
    BEGIN {
      n = split(pulls, pl, "\n"); for (i = 1; i <= n; i++) { split(pl[i], f, "\t"); k = split(f[3], c, ","); for (j = 1; j <= k; j++) if (c[j] != "") pr[c[j]] = 1 }
      n = split(units, ul, "\n"); for (i = 1; i <= n; i++) { split(ul[i], f, "\t"); k = split(f[2], c, " "); for (j = 1; j <= k; j++) if (c[j] != "") { un[c[j]] = 1; um[c[j]] = f[2] } }
      nb = split(branches, bl, "\n")
    }
    # An issue has evidence when a pull request closes it or a branch is named for it.
    function evidence(n,   i, f) {
      if (n in pr) return 1
      for (i = 1; i <= nb; i++) { split(bl[i], f, "\t"); if (f[2] ~ ("(^|[^0-9])" n "([^0-9]|$)") && f[2] !~ /^(origin\/)?fixside\//) return 1 }
      return 0
    }
    $1 == "issue" && tolower($4) ~ /(^|,)state: ?in[- ]progress(,|$)/ {
      num = $2
      if (evidence(num)) next
      # A unit is one piece of work: its agent works one branch, named for one issue, and opens one pull request, so the
      # others have none of their own; evidence on any member is evidence for all (#4904).
      if (num in un) { k = split(um[num], mem, " "); for (i = 1; i <= k; i++) if (evidence(mem[i])) next_issue = 1 }
      if (next_issue) { next_issue = 0; next }
      if (num in un) {
        if (started == "" || now - started < grace) next  # just started, with no evidence yet: give it the same grace stale_lines does
      } else if ($5 ~ /^[0-9][0-9][0-9][0-9]-/ && now - iso_epoch($5) < grace) next
      print num
    }'
}

# idle_stale_lines FACTS IDLE [CLAIMED [UNITS]]: a `stale` line for each issue of IDLE (idle_in_progress' numbers, spaced or one
# a line) that nobody holds a claim on, so the plan sets it back to Ready and plays it as ready work in the same run (#2365):
#   stale<TAB>ISSUE<TAB>ready<TAB><TAB>TITLE<TAB>idle
# CLAIMED are the numbers (spaced) that hold a live claim, read by the caller; those stay as they are. UNITS are the
# started round's units ("PR<TAB>ISSUES"): an issue of a unit some of whose members have already left In progress had
# part of its work land, so its line says `landed`, never `idle` ("nobody was on it"), and is set back once (#4904).
idle_stale_lines() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v OFS='\t' -v idle="$2" -v claimed="${3:-}" -v units="${4:-}" '
    BEGIN { n = split(idle, a, /[ \n]+/); for (i = 1; i <= n; i++) if (a[i] != "") d[a[i]] = 1; n = split(claimed, c, /[ \n]+/); for (i = 1; i <= n; i++) if (c[i] != "") cl[c[i]] = 1
      n = split(units, ul, "\n"); for (i = 1; i <= n; i++) { split(ul[i], f, "\t"); k = split(f[2], c, " "); for (j = 1; j <= k; j++) if (c[j] != "") um[c[j]] = f[2] } }
    $1 == "issue" { ip[$2] = (tolower($4) ~ /(^|,)state: ?in[- ]progress(,|$)/); rows[++nr] = $0; num[nr] = $2; ttl[nr] = $3 }
    END {
      for (r = 1; r <= nr; r++) {
        x = num[r]; if (!(x in d) || (x in cl)) continue
        why = "idle"
        if (x in um) { k = split(um[x], mem, " "); for (i = 1; i <= k; i++) if (!ip[mem[i]]) why = "landed" }
        print "stale", x, "ready", "", ttl[r], why
      }
    }'
}

# idle_freed FACTS PULLS BRANCHES UNITS STALE [STARTED]: STALE with a line added for each idle issue holding no
# claim (and not already a line of it), so the plan sets it right. STARTED (round-state-lib's started_at) is passed
# on to idle_in_progress so a unit just started keeps its grace, past which it is judged by real evidence, in this
# same look, rather than waiting for a later tick (#2451). Reads the clock and one REST call per idle issue, plus
# one per distinct run a claim names, to tell a live claim from one whose run has already ended.
idle_freed() {
  if_now=$(idle_in_progress "$1" "$2" "$3" "$(date +%s)" "$4" "${IDLE_GRACE:-300}" "${6:-}" | tr "\n" " ")
  [ -n "$if_now" ] || { printf '%s\n' "$5"; return 0; }
  if_new=$(idle_stale_lines "$1" "$if_now" "$(idle_claimed "$if_now")" "$4" | awk -F'\t' -v s="$5" 'BEGIN { n = split(s, a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); seen[f[2]] = 1 } } !($2 in seen)')
  printf '%s\n%s\n' "$5" "$if_new" | sed '/^$/d'
}

# A standing "Taken by" note (claim-lib.sh, #5202) counts as a claim here, so an issue taken by hand is not set back to Ready.
# idle_claimed NUMBERS: the numbers (spaced) among NUMBERS that hold a live claim comment, one REST call each, only for
# the few issues already read as idle. A claim is a "Claim: TOKEN" comment under four hours old, never released, and
# whose run (a "Run:" second line, for a starter in GitHub Actions) GitHub does not report as completed: a claim is
# not live for hours on its own word when the run that made it has already ended (#2328, widened by #2451 to the
# plan's own look, not only claim-stale.sh's separate pass).
idle_claimed() {
  for ic_n in $1; do
    ic_c=$(gh api "repos/{owner}/{repo}/issues/$ic_n/comments?per_page=100&sort=created&direction=desc" --jq '[.[] | select((.body | test("^Claim(: | released: )")) or '"$TAKEN_NOTE_JQ"')] | reverse | .[] | [.id, (.created_at | fromdateiso8601), (.body | split("\n")[0]), ((.body | capture("(?m)^Run: (?<r>[0-9]+)$")?.r) // "")] | @tsv' 2>/dev/null) || { printf '%s ' "$ic_n"; continue; }  # a claim read that failed is read as claimed: not known is never no claim (#3876)
    ic_c=$(printf '%s\n%s\n' "$ic_c" "$(claim_held_lines "$ic_n")" | sed '/^$/d')
    ic_ended=""
    for ic_r in $(claim_run_ids "$ic_c"); do
      if [ -n "${IDLE_OWN_RUN:-}" ] && [ "$ic_r" = "${IDLE_OWN_RUN:-}" ]; then ic_ended="$ic_ended
$ic_r"; continue; fi
      [ "$(gh api "repos/{owner}/{repo}/actions/runs/$ic_r" --jq .status 2>/dev/null)" != completed ] || ic_ended="$ic_ended
$ic_r"
    done
    [ -z "$ic_c" ] || [ -z "$(claim_live "$ic_c" "$(date +%s)" "${CLAIM_TTL:-14400}" "$ic_ended")$(taken_standing "$ic_c" "$(date +%s)" "${TAKEN_TTL:-86400}" "$ic_n")" ] || printf '%s ' "$ic_n"
  done
}

# branched_facts FACTS REFS: the issue lines of FACTS that a branch is named for (issue-N, issue-N-*, fix-N) among REFS,
# the branch names one a line, local or from origin. The plan hands only these to branch_ready_holds (claim-lib.sh),
# which starts several programs for each Ready issue it is given: here one program reads the whole board (#5541).
branched_facts() {
  { printf '%s\n\001\n' "$2"; printf '%s\n' "$1"; } | tr -d '\r' | awk -F'\t' '
    $0 == "\001" { facts = 1; next }
    !facts {
      b = $0; sub(/^refs\/heads\//, "", b); sub(/^refs\/remotes\/origin\//, "", b); sub(/^origin\//, "", b)
      if (b ~ /^issue-[0-9]+(-|$)/) { sub(/^issue-/, "", b); sub(/-.*/, "", b); has[b] = 1 }
      else if (b ~ /^fix-[0-9]+$/) { sub(/^fix-/, "", b); has[b] = 1 }
      next
    }
    $1 == "issue" && ($2 in has)'
}
