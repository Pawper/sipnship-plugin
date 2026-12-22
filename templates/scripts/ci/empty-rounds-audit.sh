#!/bin/sh
# For the nightly audit: every Ready issue whose newest notes are two or more rounds in a row that built nothing, one
# line each with what the last agent said, so the builder sees it once a day and not only as a hold on the Work tab.
# The same rule as the drive plan's own (built_nothing_twice): the drive's notes of a claim, a release or a state set
# right are passed over; any other note ends the run; a round that named the next piece ("Left:") or whose agent never
# got to work is no empty round. REST only, one call for the list and one for each Ready issue with notes (at most 100);
# prints nothing when all is well or GitHub cannot be asked. Needs GH_REPO.
repo=${GH_REPO:-}
[ -n "$repo" ] || exit 0
tab=$(printf '\t')
issues=$(gh api "repos/$repo/issues?state=open&labels=state:ready&per_page=100" --paginate \
  --jq '.[] | select(.pull_request | not) | select(.comments >= 2) | [.number, .comments, .title] | @tsv' 2>/dev/null | tr -d '\r' | head -n 100) || exit 0
[ -n "$issues" ] || exit 0
lines=$(printf '%s\n' "$issues" | while IFS="$tab" read -r n count title; do
  [ -n "$n" ] || continue
  # The newest notes only: the page that ends the list, and the one before it when that page is short.
  page=$(( (count + 99) / 100 ))
  notes=$(for p in $(( page - 1 )) "$page"; do
    [ "$p" -ge 1 ] || continue
    gh api "repos/$repo/issues/$n/comments?per_page=100&page=$p" --jq '.[] | .body | gsub("\r"; "") | gsub("\n"; "\\n")' 2>/dev/null
  done | tr -d '\r')
  said=$(printf '%s\n' "$notes" | awk '
    { L[NR] = $0 }
    END {
      k = 0; last = ""
      for (i = NR; i >= 1; i--) {
        t = L[i]; if (t ~ /^[ \t]*$/) continue
        if (t ~ /^[ \t]*(<!-- sipnship-status|Claim:|Claim released:|Claim given back|Settled:|Set back to ready|Freed:|Released:)/) continue
        if (t !~ /^[ \t]*(Nothing was built here:|Not built in )/) break
        if (k == 0) {
          if (t ~ /\\nLeft:/ || tolower(t) ~ /(could not|cannot|can.t|unable to) run (any )?(shell )?commands|no agent could start|cannot write to the worktrees folder/) exit
          last = t; sub(/\\n.*/, "", last); sub(/^[ \t]*/, "", last); sub(/^Nothing was built here:[ ]*/, "", last); gsub(/\t/, " ", last)
        }
        k++
      }
      if (k >= 2) { if (length(last) > 160) last = substr(last, 1, 157) "..."; print last }
    }')
  [ -z "$said" ] || printf -- '- #%s: %s: two rounds in a row built nothing on it; the last said: %s\n' "$n" "$title" "$said"
done)
[ -z "$lines" ] || printf 'Issues two rounds in a row built nothing on:\n%s\n' "$lines"
exit 0
