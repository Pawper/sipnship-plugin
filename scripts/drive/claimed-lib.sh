#!/bin/sh
# What the plan says of a Ready issue another starter holds a live claim on (#5522). Sourced by plan.sh after claim-lib.sh.

# claimed_why: the plain line a Ready issue another starter holds is left out of a round with (#5522).
claimed_why() {
  printf 'Another starter is working on it now, so it is left out of this round; the rest of its group still starts\n'
}

# CLAIMED_AWK: claim_live's rule (claim-lib.sh) for every issue at once, so the whole board is one program and not three
# processes an issue (#5997). claimed_read() reads CH_C ("ISSUE ID EPOCH FIRSTLINE RUN", tabs) with CH_ENDED, and sets
# live[ISSUE] for each issue with a claim made within ttl of now, not released, and not naming an ended run; order[1..seen_n]
# are the issues in the order first seen.
CLAIMED_AWK='
  function claimed_read(   n, l, i, f, t, m, ea, end, c, ci, ct, ca, cr, rel, seen) {
    m = split(ENVIRON["CH_ENDED"], ea, /[ \t\r\n]+/); for (i = 1; i <= m; i++) if (ea[i] != "") end[ea[i]] = 1
    n = split(ENVIRON["CH_C"], l, "\n")
    for (i = 1; i <= n; i++) {
      sub(/\r$/, "", l[i]); split("", f); split(l[i], f, "\t"); if (f[1] == "") continue
      if (!(f[1] in seen)) { seen[f[1]] = 1; order[++seen_n] = f[1] }
      t = f[4]
      if (t ~ /^Claim released: /) { sub(/^Claim released: /, "", t); sub(/[ \t].*/, "", t); rel[f[1], t] = 1 }
      else if (t ~ /^Claim: /) { sub(/^Claim: /, "", t); sub(/[ \t].*/, "", t); c++; ci[c] = f[1]; ct[c] = t; ca[c] = f[3]; cr[c] = f[5] }
    }
    for (i = 1; i <= c; i++) if (!((ci[i], ct[i]) in rel) && now - ca[i] <= ttl && !(cr[i] != "" && (cr[i] in end))) live[ci[i]] = 1
  }'

# claimed_holds FACTS COMMENTS NOW TTL [ENDED]: the plan's hold line for each Ready issue of FACTS (board-now.sh's lines) that
# a live claim holds (#5522). COMMENTS are "ISSUE<TAB>ID<TAB>EPOCH<TAB>FIRSTLINE<TAB>RUN" lines of claim and release comments,
# oldest first; ENDED are run ids already read as completed (claim_live). Pure.
claimed_holds() {
  CH_C=$2 CH_ENDED=${5:-} CH_WHY=$(claimed_why) awk -F'\t' -v now="$3" -v ttl="$4" "$CLAIMED_AWK"'
    BEGIN { claimed_read() }
    $1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { if ($2 in live) printf "hold\t%s\t%s\t%s\n", $2, $3, ENVIRON["CH_WHY"] }
  ' <<EOF_CH
$(printf '%s\n' "$1" | tr -d '\r')
EOF_CH
}

# claimed_ready_holds FACTS: claimed_holds from the repository's claim comments of the last CLAIM_TTL seconds, one REST read for
# the whole board, then one for each run a claim names. A read that fails holds nothing here; claim.sh still reads the issue's own
# claims before any start.
claimed_board_reads() {
  crh_lines=""; crh_ended=""
  crh_ttl=${CLAIM_TTL:-14400}; crh_now=$(date +%s); crh_since=$(recent_since "$crh_now")
  [ -n "$crh_since" ] || return 0
  crh_lines=$(gh api --paginate "repos/{owner}/{repo}/issues/comments?since=$crh_since&per_page=100" --jq '.[] | select(.body | test("^Claim(: | released: )")) | [(.issue_url | split("/") | last), .id, (.created_at | fromdateiso8601), (.body | split("\n")[0] | gsub("[\r\t]"; " ")), ((.body | capture("(?m)^Run: (?<r>[0-9]+)$")?.r) // "")] | @tsv' 2>/dev/null) || return 0
  [ -n "$crh_lines" ] || return 0
  crh_ended=""
  for crh_r in $(printf '%s\n' "$crh_lines" | tr -d '\r' | awk -F'\t' -v min=$((crh_now - crh_ttl)) '$5 != "" && $3 + 0 >= min && !seen[$5]++ { print $5 }'); do
    [ "$(gh api --cache 60s "repos/{owner}/{repo}/actions/runs/$crh_r" --jq .status 2>/dev/null)" != completed ] || crh_ended="$crh_ended
$crh_r"
  done
}

# claimed_ready_holds FACTS: claimed_holds from the repository's claim comments (claimed_board_reads).
claimed_ready_holds() {
  claimed_board_reads
  [ -n "$crh_lines" ] || return 0
  if [ -n "${PLAN_CLAIMED_KEPT:-}" ]; then mkdir -p "$(dirname "$PLAN_CLAIMED_KEPT")" 2>/dev/null; { printf '%s\n' "$crh_ended" | tr '\n' ' '; printf '\n%s\n' "$crh_lines"; } > "$PLAN_CLAIMED_KEPT" 2>/dev/null; fi  # kept for a look short of time (#6814)
  claimed_holds "$1" "$crh_lines" "$crh_now" "$crh_ttl" "$crh_ended"
}

# claimed_kept_holds FACTS (#6814): claimed_holds from the claims an earlier look kept (PLAN_CLAIMED_KEPT), with no call, for a
# look short of time. A claim older than its window runs out as it does for a fresh read. Nothing kept holds nothing.
claimed_kept_holds() {
  [ -n "${PLAN_CLAIMED_KEPT:-}" ] && [ -f "$PLAN_CLAIMED_KEPT" ] || return 0
  ckh_ended=$(head -n 1 "$PLAN_CLAIMED_KEPT" | tr -d '\r'); ckh_lines=$(tail -n +2 "$PLAN_CLAIMED_KEPT" | sed '/^$/d')
  [ -n "$ckh_lines" ] || return 0
  claimed_holds "$1" "$ckh_lines" "$(date +%s)" "${CLAIM_TTL:-14400}" "$ckh_ended"
}

# claimed_reason: the plain line a red change another starter is working on is left without a fix agent with (#5834).
claimed_reason() {
  printf 'another starter is working on it now, so it is shown as worked on and no fix agent is sent\n'
}

# claimed_issues COMMENTS NOW TTL [ENDED]: the issue numbers, one a line, that a live claim holds. COMMENTS are
# claimed_holds' lines. Pure.
claimed_issues() {
  CH_C=$1 CH_ENDED=${4:-} awk -v now="$2" -v ttl="$3" "$CLAIMED_AWK"'
    BEGIN { claimed_read(); for (i = 1; i <= seen_n; i++) if (order[i] in live) print order[i] }' </dev/null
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

# red_asked_reds SNAPSHOT ASKS NOW TTL (#6219): SNAPSHOT with each red change an agent was already asked for read as waiting,
# never as owed a fix goal again, the way fix-owed.sh reads it: ASKS are "CHANGE<TAB>ASKED<TAB>PUSHED" lines (epoch seconds),
# and a change whose newest "Fix agent asked" note is not older than its last push, and under TTL old, is shown as worked on.
# A new push, or an ask past TTL with nobody heard from, puts the change back as owed. A held change, or one with a word of
# its own, keeps it. Pure.
red_asked_reds() {
  [ -n "$2" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | RA_ASKS=$2 awk -F'\t' -v OFS='\t' -v now="$3" -v ttl="$4" '
    BEGIN {
      n = split(ENVIRON["RA_ASKS"], a, "\n")
      for (i = 1; i <= n; i++) {
        sub(/\r$/, "", a[i]); split(a[i], f, "\t")
        if (f[2] ~ /^[0-9]+$/ && f[3] ~ /^[0-9]+$/ && f[2] + 0 >= f[3] + 0 && now - f[2] < ttl) hit[f[1]] = 1
      }
    }
    $1 == "pr" && $4 == "red" && $8 != "yes" && ($2 in hit) && $11 != "fixed" && $11 != "waiting" {
      while (NF < 14) $(NF + 1) = ""
      $11 = "waiting"; $15 = "an agent was already asked to fix it and has not finished, so no second agent is sent"
    }
    { print }'
}

# plan_red_asked SNAPSHOT: red_asked_reds with the notes and the pushes read from the repository (REST), only for red changes
# that are not held and have no word of their own. A read that fails leaves that change as it was.
plan_red_asked() {
  pra_rows=$(printf '%s\n' "$1" | awk -F'\t' '$1 == "pr" && $4 == "red" && $8 != "yes" && $11 != "fixed" && $11 != "waiting" { print $2 }')
  [ -n "$pra_rows" ] || { printf '%s\n' "$1"; return 0; }
  pra_now=$(date +%s)
  pra_asks=$(for pra_n in $pra_rows; do
    pra_sha=$(printf '%s\n' "${pr_shas:-}" | awk -F'\t' -v n="$pra_n" '$1 + 0 == n + 0 { sub(/[ \t\r]+$/, "", $2); print $2; exit }')
    [ -n "$pra_sha" ] || continue
    pra_at=$(gh api "repos/{owner}/{repo}/issues/$pra_n/comments?$(comments_page "$pra_n")" --jq 'reverse | [.[] | select(.body | startswith("Fix agent asked")) | (.created_at | fromdateiso8601)] | max // ""' 2>/dev/null | tr -d '\r')
    [ -n "$pra_at" ] || continue
    pra_pushed=$(gh api "repos/{owner}/{repo}/commits/$pra_sha" --jq '.commit.committer.date | fromdateiso8601' 2>/dev/null | tr -d '\r')
    printf '%s\t%s\t%s\n' "$pra_n" "$pra_at" "$pra_pushed"
  done)
  red_asked_reds "$1" "$pra_asks" "$pra_now" "${CLAIM_TTL:-14400}"
}

# carries_commits ABOVE BELOW (#6227): "yes" when the commit ABOVE has the commit BELOW in its history and is not it (the
# merge base of the two is BELOW). REST: one compare, one commit listed. A read that fails says no.
carries_commits() {
  [ -n "$1" ] && [ -n "$2" ] && [ "$1" != "$2" ] || { echo no; return 0; }
  [ "$(gh api "repos/{owner}/{repo}/compare/$2...$1?per_page=1" --jq .merge_base_commit.sha 2>/dev/null | tr -d '\r')" = "$2" ] && echo yes || echo no
}

# carried_stuck SNAPSHOT: the open changes the plan would send an agent to, as "CHANGE<TAB>TITLE", one a line: red and owed a
# fix, or conflicting with main and owed a merge, never held, busy, paused, waiting or pending. Pure.
carried_stuck() {
  printf '%s\n' "$1" | awk -F'\t' '$1 == "pr" && $8 != "yes" && $9 != "yes" && $10 != "paused" && $10 != "yes" && $11 != "waiting" && ($4 == "red" || $5 == "conflicting") { print $2 "\t" $3 }'
}

# carried_pairs STUCK SHAS: "CARRYING<TAB>CARRIED" for each pair of STUCK changes where one's head holds the other's (SHAS are
# "CHANGE<TAB>HEAD" lines). A bounded number of compares, so a crowded board costs a bounded read.
carried_pairs() {
  cp_max=${CARRIED_COMPARES:-40}; cp_done=0
  for cp_a in $(printf '%s\n' "$1" | cut -f1); do
    cp_sa=$(printf '%s\n' "$2" | awk -F'\t' -v n="$cp_a" '$1 + 0 == n + 0 { sub(/[ \t\r]+$/, "", $2); print $2; exit }')
    for cp_b in $(printf '%s\n' "$1" | cut -f1); do
      [ "$cp_a" != "$cp_b" ] && [ "$cp_done" -lt "$cp_max" ] || continue
      cp_sb=$(printf '%s\n' "$2" | awk -F'\t' -v n="$cp_b" '$1 + 0 == n + 0 { sub(/[ \t\r]+$/, "", $2); print $2; exit }')
      cp_done=$((cp_done + 1))
      [ "$(carries_commits "$cp_sb" "$cp_sa")" != yes ] || printf '%s\t%s\n' "$cp_b" "$cp_a"
    done
  done
}

# carried_apply SNAPSHOT PAIRS: SNAPSHOT with each carrying change in PAIRS ("CARRYING<TAB>CARRIED") read as waiting, never as
# owed an agent of its own, when the carried change it holds is itself owed one; of a chain, the first carried change leads. A
# pair whose carried change is not owed leaves the carrying one as it was. Pure.
carried_apply() {
  [ -n "$2" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | CA_PAIRS=$2 CA_STUCK=$(carried_stuck "$1") awk -F'\t' -v OFS='\t' '
    BEGIN {
      n = split(ENVIRON["CA_STUCK"], s, "\n"); for (i = 1; i <= n; i++) { split(s[i], f, "\t"); if (f[1] != "") title[f[1]] = f[2] }
      m = split(ENVIRON["CA_PAIRS"], p, "\n")
      for (i = 1; i <= m; i++) { split(p[i], f, "\t"); if ((f[1] in title) && (f[2] in title) && !(f[1] in by)) by[f[1]] = f[2] }
      for (k in by) { c = by[k]; hops = 0; while ((c in by) && hops++ < 20) c = by[c]; lead[k] = c }
    }
    $1 == "pr" && ($2 in lead) {
      while (NF < 14) $(NF + 1) = ""
      $11 = "waiting"; $15 = "it carries the commits of “" title[lead[$2]] "” (change #" lead[$2] "), so one agent works the pair, that one first, and none is sent here"
    }
    { print }'
}

# plan_carried SNAPSHOT: carried_apply with the pairs read from the repository (REST), only among changes owed an agent.
plan_carried() {
  pc_stuck=$(carried_stuck "$1")
  [ "$(printf '%s\n' "$pc_stuck" | sed '/^$/d' | wc -l | tr -d ' ')" -ge 2 ] || { printf '%s\n' "$1"; return 0; }
  carried_apply "$1" "$(carried_pairs "$pc_stuck" "${pr_shas:-}")"
}

# carried_waits (#6227): fix-owed.sh's own pairing. A change that carries another open change's commits sends no agent of its
# own while the pair has one: the carried change, owed or already with an agent, leads, and the carrying one is told to wait.
# Reads list (the open changes, fields split by $us, number then head), tab, fo_pair (changes already with an agent) and rows
# (the changes owed one); takes each carrying change out of rows and adds its line to stood. No call for under two in play.
carried_waits() {
  [ -n "$rows" ] || return 0
  fo_in_play="$fo_pair $(printf '%s' "$rows" | cut -f1 | tr '\n' ' ')"
  [ "$(printf '%s\n' $fo_in_play | sed '/^$/d' | wc -l | tr -d ' ')" -ge 2 ] || return 0
  fo_kept=""
  while IFS="$tab" read -r fo_b fo_rest; do
    [ -n "$fo_b" ] || continue
    fo_sb=$(printf '%s\n' "$list" | awk -F"$us" -v n="$fo_b" '$1 == n { print $2; exit }'); fo_lead=""
    for fo_a in $fo_in_play; do
      [ "$fo_a" != "$fo_b" ] || continue
      fo_sa=$(printf '%s\n' "$list" | awk -F"$us" -v n="$fo_a" '$1 == n { print $2; exit }')
      [ "$(carries_commits "$fo_sb" "$fo_sa")" != yes ] || { fo_lead=$fo_a; break; }
    done
    if [ -n "$fo_lead" ]; then stood="${stood}fix-waits $fo_b: it carries the commits of change $fo_lead, so the one agent for the pair goes to that change first
"
    else fo_kept="${fo_kept}${fo_b}${tab}${fo_rest}
"; fi
  done <<EOF_CARRY
$rows
EOF_CARRY
  rows=$fo_kept
}
