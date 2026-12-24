#!/bin/sh
# An issue taken by hand with a plain "Taken by" note (specs/023-drive-on-work, #5202, #5766). Sourced beside
# claim-lib.sh. The text functions run nothing; taken_ready_holds is the one that reads GitHub.

# A plain "Taken by" note (#5202). A session that takes an issue by hand may only say so: a comment whose first line starts
# "Taken by " holds the issue for TAKEN_TTL seconds (a day unless set), until a later comment whose first line starts
# "No longer taken". A newer note starts the time again. Only the repository's own people and the app are read: a comment
# from anyone else never holds work.
# A note that says no round should start the issue (anywhere in it) does not run out (#5766): the work left on it must
# happen once, so it holds until "No longer taken", whatever a later "Taken by" note says.

# The jq test on one comment that picks those two lines.
TAKEN_NOTE_JQ='((.body | test("^(Taken by |No longer taken)")) and ((.author_association // "" | test("^(OWNER|MEMBER|COLLABORATOR)$")) or .user.login == "sipnship[bot]"))'

# The jq for a comment's first line as every reader takes it: a "Taken by" note that says further down that no round
# should start the issue carries those words up to the first line, where taken_standing reads them.
TAKEN_FIRST_JQ='((.body | split("\n")[0] | gsub("[\r\t]"; " ")) as $f | if ($f | startswith("Taken by ")) and (.body | test("no round (should|must|may|is to) start"; "i")) and ($f | test("no round (should|must|may|is to) start"; "i") | not) then $f + " (no round should start this)" else $f end)'

# taken_standing LINES NOW TTL [ISSUE]: LINES are "ISSUE<TAB>EPOCH<TAB>FIRSTLINE" (other lines are passed over); with
# ISSUE given, every line is read as that issue's, whatever its first column holds (claim_comments' lines carry a
# comment number there). One line per issue a note holds now: "ISSUE<TAB>HOURS LEFT<TAB>NOTE", HOURS LEFT 0 for a note
# that does not run out.
taken_standing() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="$2" -v ttl="$3" -v one="${4:-}" '
    $3 !~ /^(Taken by |No longer taken)/ { next }
    { k = (one != "") ? one : $1; if ((k in at) && $2 + 0 < at[k]) next; if (!(k in at)) ord[++n] = k; at[k] = $2 + 0
      if ($3 ~ /^No longer taken/) { delete lasting[k]; line[k] = $3; next }
      if (tolower($3) ~ /no round (should|must|may|is to) start/) lasting[k] = $3
      line[k] = $3 }
    END {
      for (i = 1; i <= n; i++) {
        k = ord[i]; left = ttl - (now - at[k])
        if (k in lasting) { printf "%s\t0\t%s\n", k, substr(lasting[k], 1, 160); continue }
        if (line[k] ~ /^Taken by / && left > 0) printf "%s\t%d\t%s\n", k, int((left + 3599) / 3600), substr(line[k], 1, 160)
      }
    }'
}

# taken_why HOURS NOTE: why the issue is held, and how the note ends.
taken_why() {
  [ "$1" != 0 ] || { printf 'Marked as taken: "%s" It stays held until a comment that starts "No longer taken"\n' "$2"; return 0; }
  printf 'Marked as taken: "%s" It ends with a comment that starts "No longer taken", or by itself in %s hour%s\n' "$2" "$1" "$([ "$1" = 1 ] || echo s)"
}

# taken_holds FACTS STANDING: the plan's hold line for each Ready issue of FACTS (board-now.sh's lines) that STANDING
# (taken_standing's lines) names.
taken_holds() {
  printf '%s\n' "$2" | while IFS='	' read -r th_n th_h th_note; do
    [ -n "$th_n" ] || continue
    th_title=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v n="$th_n" '$1 == "issue" && $2 == n && ("," $4 ",") ~ /,(state: ?)?ready,/ { print $3; exit }')
    [ -z "$th_title" ] || printf 'hold\t%s\t%s\t%s\n' "$th_n" "$th_title" "$(taken_why "$th_h" "$th_note")"
  done
}

# taken_ready_holds FACTS: taken_holds from the repository's comments of the last TAKEN_TTL seconds, one REST read for
# the whole board. A note that does not run out can be older than that window, so one search names the open issues whose
# comments hold its words, and the notes of the Ready ones among them are read, a call each. Reading a longer window
# instead would cost the look dozens of calls on a busy board. A read that fails holds nothing here; claim.sh still
# reads the issue's own notes before any start.
taken_ready_holds() {
  trh_ttl=${TAKEN_TTL:-86400}; trh_now=$(date +%s); trh_at=$((trh_now - trh_ttl))
  trh_since=$(date -u -d "@$trh_at" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$trh_at" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)
  [ -n "$trh_since" ] || return 0
  trh_jq=".[] | select($TAKEN_NOTE_JQ) | [(.issue_url | split(\"/\") | last), (.created_at | fromdateiso8601), $TAKEN_FIRST_JQ] | @tsv"
  trh_lines=$(gh api --paginate "repos/{owner}/{repo}/issues/comments?since=$trh_since&per_page=100" --jq "$trh_jq" 2>/dev/null) || trh_lines=
  trh_found=$(gh api "search/issues?q=repo:{owner}/{repo}+is:issue+is:open+in:comments+%22Taken+by%22+%22no+round%22&per_page=50" --jq '.items[].number' 2>/dev/null | tr -d '\r')
  trh_ready=" $(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { printf "%s ", $2 }')"
  for trh_n in $trh_found; do
    case "$trh_ready" in *" $trh_n "*) ;; *) continue ;; esac
    trh_lines="$trh_lines
$(gh api --paginate "repos/{owner}/{repo}/issues/$trh_n/comments?per_page=100" --jq "$trh_jq" 2>/dev/null)"
  done
  taken_holds "$1" "$(taken_standing "$trh_lines" "$trh_now" "$trh_ttl")"
}
