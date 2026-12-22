#!/bin/sh
# What the plan says of a Ready issue another starter holds a live claim on (#5522). Sourced by plan.sh after claim-lib.sh.

# claimed_why: the plain line a Ready issue another starter holds is left out of a round with (#5522).
claimed_why() {
  printf 'Another starter is working on it now, so it is left out of this round; the rest of its group still starts\n'
}

# claimed_holds FACTS COMMENTS NOW TTL [ENDED]: the plan's hold line for each Ready issue of FACTS (board-now.sh's lines) that
# a live claim holds (#5522). COMMENTS are "ISSUE<TAB>ID<TAB>EPOCH<TAB>FIRSTLINE<TAB>RUN" lines of claim and release comments,
# oldest first; ENDED are run ids already read as completed (claim_live). Pure.
claimed_holds() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { print $2 "\t" $3 }' | while IFS='	' read -r ch_n ch_title; do
    [ -n "$ch_n" ] || continue
    ch_c=$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v n="$ch_n" '$1 == n { print $2 "\t" $3 "\t" $4 "\t" $5 }')
    [ -n "$ch_c" ] || continue
    [ -z "$(claim_live "$ch_c" "$3" "$4" "${5:-}")" ] || printf 'hold\t%s\t%s\t%s\n' "$ch_n" "$ch_title" "$(claimed_why)"
  done
}

# claimed_ready_holds FACTS: claimed_holds from the repository's claim comments of the last CLAIM_TTL seconds, one REST read for
# the whole board, then one for each run a claim names. A read that fails holds nothing here; claim.sh still reads the issue's own
# claims before any start.
claimed_ready_holds() {
  crh_ttl=${CLAIM_TTL:-14400}; crh_now=$(date +%s); crh_at=$((crh_now - crh_ttl))
  crh_since=$(date -u -d "@$crh_at" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$crh_at" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)
  [ -n "$crh_since" ] || return 0
  crh_lines=$(gh api --paginate "repos/{owner}/{repo}/issues/comments?since=$crh_since&per_page=100" --jq '.[] | select(.body | test("^Claim(: | released: )")) | [(.issue_url | split("/") | last), .id, (.created_at | fromdateiso8601), (.body | split("\n")[0] | gsub("[\r\t]"; " ")), ((.body | capture("(?m)^Run: (?<r>[0-9]+)$")?.r) // "")] | @tsv' 2>/dev/null) || return 0
  [ -n "$crh_lines" ] || return 0
  crh_ended=""
  for crh_r in $(printf '%s\n' "$crh_lines" | tr -d '\r' | awk -F'\t' '$5 != "" && !seen[$5]++ { print $5 }'); do
    [ "$(gh api "repos/{owner}/{repo}/actions/runs/$crh_r" --jq .status 2>/dev/null)" != completed ] || crh_ended="$crh_ended
$crh_r"
  done
  claimed_holds "$1" "$crh_lines" "$crh_now" "$crh_ttl" "$crh_ended"
}
