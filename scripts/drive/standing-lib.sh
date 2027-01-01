#!/bin/sh
# What the drive never starts and never resets (#7184): an issue a project marked as standing (a register, an epic,
# label `standing`), and an In progress issue no agent of the drive ever claimed. Sourced by plan.sh.

# facts_without_standing FACTS: FACTS without the lines of an issue labelled `standing`, so no later step of the plan
# proposes it, counts it as running, or sets its State right. Pure.
facts_without_standing() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $1 == "issue" { n = split($4, a, ","); for (i = 1; i <= n; i++) { l = tolower(a[i]); gsub(/^[ \t]+|[ \t]+$/, "", l); if (l == "standing") next } }
    { print }'
}

# ever_claimed ISSUE: "yes" when a claim comment of the drive's agents (claim.sh: "Claim: ..." or "Claim released: ...")
# or a standing "Taken by" note was ever written on the issue; "no" when its comments were read and hold none; "unread"
# when they could not be read, which is never read as "no" (#3876).
ever_claimed() {
  ec_n=$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '[.[] | select(.body | test("^(Claim(: | released: )|Taken by)"))] | length' 2>/dev/null | tr -d '\r')
  case "$ec_n" in
    '') echo unread ;;
    0) echo no ;;
    *[!0-9]*) echo unread ;;
    *) echo yes ;;
  esac
}

# stale_only_drive_work STALE UNITS: the `stale` lines of STALE that are the drive's to set right. A line putting an
# issue back to Ready is kept only when the issue is one of the started round's units (UNITS, "PR<TAB>ISSUES" a line) or
# an agent of the drive once claimed it; one nobody ever claimed belongs to the builder, and its line is dropped. Every
# line dropped is said as `left<TAB>ISSUE<TAB>TITLE`, after the kept ones, for the caller to tell the builder. Lines
# that wait on the builder, and ones a unit's landing ends (`landed`), are always kept.
stale_only_drive_work() {
  so_keep=""; so_left=""
  so_units=$(printf '%s\n' "$2" | awk -F'\t' '{ print $2 }' | tr '\n' ' ')
  while IFS= read -r so_l; do
    [ -n "$so_l" ] || continue
    so_n=$(printf '%s' "$so_l" | cut -f2); so_to=$(printf '%s' "$so_l" | cut -f3); so_why=$(printf '%s' "$so_l" | cut -f6)
    if [ "$so_to" != ready ] || [ "$so_why" = landed ] || case " $so_units " in *" $so_n "*) true ;; *) false ;; esac; then so_keep="$so_keep$so_l
"; continue; fi
    if [ "$(ever_claimed "$so_n")" = yes ]; then so_keep="$so_keep$so_l
"; else so_left="$so_left$(printf 'left\t%s\t%s' "$so_n" "$(printf '%s' "$so_l" | cut -f5)")
"; fi
  done <<EOF_STALE
$1
EOF_STALE
  printf '%s%s' "$so_keep" "$so_left" | sed '/^$/d'
}

# stale_left_say LEFT: one plain line for each `left` line stale_only_drive_work dropped.
stale_left_say() {
  printf '%s\n' "$1" | awk -F'\t' '$1 == "left" { printf "left: #%s \"%s\" is In progress, but no agent of the drive ever started it, so it is left as it is; put it back to Ready yourself when you want it built, or label it standing to keep rounds away from it.\n", $2, $3 }'
}
