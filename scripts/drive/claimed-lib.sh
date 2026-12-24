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
claimed_board_reads() {
  crh_lines=""; crh_ended=""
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
}

# claimed_ready_holds FACTS: claimed_holds from the repository's claim comments (claimed_board_reads).
claimed_ready_holds() {
  claimed_board_reads
  [ -n "$crh_lines" ] || return 0
  claimed_holds "$1" "$crh_lines" "$crh_now" "$crh_ttl" "$crh_ended"
}

# claimed_reason: the plain line a red change another starter is working on is left without a fix agent with (#5834).
claimed_reason() {
  printf 'another starter is working on it now, so it is shown as worked on and no fix agent is sent\n'
}

# claimed_issues COMMENTS NOW TTL [ENDED]: the issue numbers, one a line, that a live claim holds. COMMENTS are
# claimed_holds' lines. Pure.
claimed_issues() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 != "" && !seen[$1]++ { print $1 }' | while IFS= read -r ci_n; do
    ci_c=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v n="$ci_n" '$1 == n { print $2 "\t" $3 "\t" $4 "\t" $5 }')
    [ -z "$(claim_live "$ci_c" "$2" "$3" "${4:-}")" ] || printf '%s\n' "$ci_n"
  done
}

# claimed_reds SNAPSHOT PR_LIST CLAIMED: SNAPSHOT with each red change another starter works on read as waiting, never as
# owed a fix goal (#5834): a red pull request that is not held, whose own number or any issue it closes is in CLAIMED (the
# numbers claimed_issues printed), gets the main-red word "waiting" and its reason as the 15th field, as plan_red_waits
# does (propose_round shows it as worked on, with no fix-pr line). PR_LIST fields are split by \037: number first, closes
# sixth. A change that is not red, is held, or already has a word of its own keeps it. Pure.
claimed_reds() {
  [ -n "$3" ] || { printf '%s\n' "$1"; return 0; }
  cr_why=$(claimed_reason)
  printf '%s\n' "$1" | CR_LIST=$2 CR_CLAIMED=$3 CR_WHY=$cr_why awk -F'\t' -v OFS='\t' '
    BEGIN {
      n = split(ENVIRON["CR_CLAIMED"], c, "\n"); for (i = 1; i <= n; i++) if (c[i] != "") live[c[i]] = 1
      m = split(ENVIRON["CR_LIST"], l, "\n")
      for (i = 1; i <= m; i++) {
        split(l[i], f, "\037"); k = split(f[6], cl, ",")
        for (j = 1; j <= k; j++) if (cl[j] in live) hit[f[1]] = 1
        if (f[1] in live) hit[f[1]] = 1
      }
    }
    $1 == "pr" && $4 == "red" && $8 != "yes" && ($2 in hit) && $11 != "fixed" && $11 != "waiting" {
      while (NF < 14) $(NF + 1) = ""
      $11 = "waiting"; $15 = ENVIRON["CR_WHY"]
    }
    { print }'
}

# plan_red_claimed SNAPSHOT PR_LIST: claimed_reds with the claims read from the repository, one read for the board (REST).
# Skipped, with no call, when no open red change is unheld. A read that fails leaves the snapshot as it was.
plan_red_claimed() {
  [ -n "$(printf '%s\n' "$1" | awk -F'\t' '$1 == "pr" && $4 == "red" && $8 != "yes" { print "x"; exit }')" ] || { printf '%s\n' "$1"; return 0; }
  claimed_board_reads
  [ -n "$crh_lines" ] || { printf '%s\n' "$1"; return 0; }
  claimed_reds "$1" "$2" "$(claimed_issues "$crh_lines" "$crh_now" "$crh_ttl" "$crh_ended")"
}
