# Sourced, never run. A red change whose own note says it waits on another change (#5600): no agent is sent to it
# while that one is open, and it wants main merged in once it has ended.

# waits_named NOTES: NOTES are a change's comments, one a line, oldest first. The number the newest note says the change
# waits on ("waits on #12", "waiting for the fix in change #12", "the fix is in #12", "Waits on: #12"), or nothing. The
# drive's own "Fix agent asked" notes are not read, and "no longer waits" ends the wait.
waits_named() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    { l = tolower($0) }
    l ~ /^fix agent asked/ { next }
    l ~ /(no longer|not) (waits|waiting|blocked)/ { said = ""; next }
    {
      if (match(l, /(waits|waiting|blocked)( (on|for|by)|:)( (on|for))?:? [^#.;]*#[0-9]+/) || match(l, /fix( for (it|this|that))? is( already)?( open)? (in|as) [^#.;]*#[0-9]+/)) {
        s = substr(l, RSTART, RLENGTH); sub(/.*#/, "", s); said = s
      }
    }
    END { if (said != "") print said }'
}

# red_waits CHANGE PUSHED [NOTES]: for a red change, what its own note says it waits on: "open<TAB>N<TAB>TITLE" while that change
# is open, "landed<TAB>N<TAB>TITLE" when it ended after the red change's newest commit (PUSHED, epoch seconds), so the red
# one wants main merged in and its checks run again, or nothing (no note, not a change, or pushed to since it ended: its
# failure is its own). NOTES, when given, are its comments already read, one a line, oldest first. GitHub can show a landed change as closed rather than merged, so its end is read, not its merge.
red_waits() {
  if [ $# -ge 3 ]; then rw_notes=$3; else rw_notes=$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[] | .body | gsub("[\r\n]+"; " ")' 2>/dev/null) || return 0; fi
  rw_n=$(waits_named "$rw_notes")
  [ -n "$rw_n" ] && [ "$rw_n" != "$1" ] || return 0
  rw_at=$(gh api "repos/{owner}/{repo}/pulls/$rw_n" --jq '[.state, ((.closed_at // "") | if . == "" then "0" else (fromdateiso8601 | tostring) end), .title] | @tsv' 2>/dev/null | tr -d '\r')
  case "$rw_at" in
    open"	"*) printf 'open\t%s\t%s\n' "$rw_n" "$(printf '%s' "$rw_at" | cut -f3)" ;;
    closed"	"*)
      rw_end=$(printf '%s' "$rw_at" | cut -f2)
      case "${2:-}" in ''|*[!0-9]*) return 0 ;; esac
      [ "$rw_end" -le "$2" ] 2>/dev/null || printf 'landed\t%s\t%s\n' "$rw_n" "$(printf '%s' "$rw_at" | cut -f3)" ;;
  esac
}

# waits_why TITLE NUMBER: the plain words a waiting red change carries in the round.
waits_why() { printf 'it waits on the fix in “%s” (change #%s), so no agent is sent until that one lands\n' "$1" "$2"; }

# plan_red_waits SNAPSHOT: the snapshot's red changes that are not held, read for a note that they wait on another change.
# One that does gets the mainred word "waiting" and, as a 15th field, its own reason (propose_round); one whose named
# change has since ended gets "fixed", so main is merged in and its checks run again before any fix is asked.
plan_red_waits() {
  prw_said=$(printf '%s\n' "$1" | awk -F'\t' '$1 == "pr" && $4 == "red" && $8 != "yes" { print $2 }' | while IFS= read -r prw_n; do
    prw_sha=$(printf '%s\n' "${pr_shas:-}" | awk -F'\t' -v n="$prw_n" '$1 + 0 == n + 0 { sub(/[ \t\r]+$/, "", $2); print $2; exit }')
    prw_at=""; [ -z "$prw_sha" ] || prw_at=$(gh api "repos/{owner}/{repo}/commits/$prw_sha" --jq '.commit.committer.date | fromdateiso8601' 2>/dev/null | tr -d '\r')
    prw=$(red_waits "$prw_n" "$prw_at")
    case "$prw" in
      open"	"*) printf '%s\twaiting\t%s\n' "$prw_n" "$(waits_why "$(printf '%s' "$prw" | cut -f3)" "$(printf '%s' "$prw" | cut -f2)")" ;;
      landed"	"*) printf '%s\tfixed\t\n' "$prw_n" ;;
    esac
  done)
  [ -n "$prw_said" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | PRW=$prw_said awk -F'\t' -v OFS='\t' '
    BEGIN { n = split(ENVIRON["PRW"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); word[f[1]] = f[2]; why[f[1]] = f[3] } }
    $1 == "pr" && ($2 in word) { while (NF < 14) $(NF + 1) = ""; $11 = word[$2]; $15 = why[$2] }
    { print }'
}
