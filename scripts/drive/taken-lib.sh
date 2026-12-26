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
  # One program for the whole list, never an awk and two more an issue (#5997). The words are taken_why's.
  TH_S=$2 awk -F'\t' '
    $1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { if (!($2 in title)) title[$2] = $3 }
    END {
      n = split(ENVIRON["TH_S"], l, "\n")
      for (i = 1; i <= n; i++) {
        split("", f); split(l[i], f, "\t"); if (f[1] == "" || title[f[1]] == "") continue
        if (f[2] == "0") why = "Marked as taken: \"" f[3] "\" It stays held until a comment that starts \"No longer taken\""
        else why = "Marked as taken: \"" f[3] "\" It ends with a comment that starts \"No longer taken\", or by itself in " f[2] " hour" (f[2] == "1" ? "" : "s")
        printf "hold\t%s\t%s\t%s\n", f[1], title[f[1]], why
      }
    }' <<EOF_TH
$(printf '%s\n' "$1" | tr -d '\r')
EOF_TH
}

# recent_since NOW: the "since" time every script of a look asks for the repository's recent comments from, for claims and
# "Taken by" notes alike: the longer of the two windows, from the start of its hour, so their requests are one request and
# the look reads it once (#5563). Each reader drops what is older than its own window.
recent_since() {
  rs_ttl=${TAKEN_TTL:-86400}; [ "${CLAIM_TTL:-14400}" -le "$rs_ttl" ] || rs_ttl=$CLAIM_TTL
  rs_at=$(( ($1 - rs_ttl) / 3600 * 3600 ))
  date -u -d "@$rs_at" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$rs_at" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null
}

# taken_ready_holds FACTS: taken_holds from the repository's comments of the last TAKEN_TTL seconds, one REST read for
# the whole board. A note that does not run out can be older than that window, so one search names the open issues whose
# comments hold its words, and the notes of the Ready ones among them are read, a call each. Reading a longer window
# instead would cost the look dozens of calls on a busy board. What stands is kept (PLAN_TAKEN_KEPT, #6189), so a read
# that fails holds from what was kept; claim.sh still reads the issue's own notes before any start.
taken_ready_holds() {
  trh_ttl=${TAKEN_TTL:-86400}; trh_now=$(date +%s); trh_since=$(recent_since "$trh_now")
  [ -n "$trh_since" ] || return 0
  trh_ok=yes; trh_old=yes
  trh_jq=".[] | select($TAKEN_NOTE_JQ) | [(.issue_url | split(\"/\") | last), (.created_at | fromdateiso8601), $TAKEN_FIRST_JQ] | @tsv"
  trh_lines=$(gh api --paginate "repos/{owner}/{repo}/issues/comments?since=$trh_since&per_page=100" --jq "$trh_jq" 2>/dev/null) || { trh_lines=; trh_ok=no; }
  trh_found=$(gh api "search/issues?q=repo:{owner}/{repo}+is:issue+is:open+in:comments+%22Taken+by%22+%22no+round%22+-label:drive&per_page=50" --jq '.items[].number' 2>/dev/null) || { trh_found=; trh_old=no; }
  trh_ready=" $(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { printf "%s ", $2 }')"
  for trh_n in $(printf '%s' "$trh_found" | tr -d '\r'); do
    case "$trh_ready" in *" $trh_n "*) ;; *) continue ;; esac
    trh_own=$(gh api --paginate "repos/{owner}/{repo}/issues/$trh_n/comments?per_page=100" --jq "$trh_jq" 2>/dev/null) || trh_old=no
    trh_lines="$trh_lines
$trh_own"
  done
  trh_stand=$(taken_standing "$trh_lines" "$trh_now" "$trh_ttl")
  if [ -n "${PLAN_TAKEN_KEPT:-}" ]; then
    if [ "$trh_ok$trh_old" = yesyes ]; then
      mkdir -p "$(dirname "$PLAN_TAKEN_KEPT")" 2>/dev/null
      printf '%s\n' "$trh_stand" | awk -F'\t' -v OFS='\t' -v now="$trh_now" 'NF { print $1, ($2 == 0 ? 0 : now + $2 * 3600), $3 }' > "$PLAN_TAKEN_KEPT" 2>/dev/null
    else
      # A failed search alone loses only the notes that do not run out; a failed window read may lose any of them.
      trh_only=; [ "$trh_ok" = no ] || trh_only=lasting
      trh_stand=$(printf '%s\n%s\n' "$trh_stand" "$(taken_kept_standing "$trh_now" "$trh_only")" | awk -F'\t' 'NF && !seen[$1]++')
    fi
  fi
  taken_holds "$1" "$trh_stand"
}

# taken_kept_standing NOW [lasting]: taken_standing's lines from what an earlier look kept (PLAN_TAKEN_KEPT), those still
# standing at NOW; with "lasting", only the notes that do not run out.
taken_kept_standing() {
  [ -n "${PLAN_TAKEN_KEPT:-}" ] && [ -f "$PLAN_TAKEN_KEPT" ] || return 0
  tr -d '\r' < "$PLAN_TAKEN_KEPT" | awk -F'\t' -v OFS='\t' -v now="$1" -v only="${2:-}" '
    NF && ($2 == 0 || (only == "" && $2 > now)) { print $1, ($2 == 0 ? 0 : int(($2 - now + 3599) / 3600)), $3 }'
}

# taken_kept_holds FACTS: taken_holds from what an earlier look kept, with no call (a look short of time, #6189).
taken_kept_holds() {
  taken_holds "$1" "$(taken_kept_standing "$(date +%s)")"
}

# taken_board_standing: taken_standing's lines for every open issue a note holds (#5847), whatever its state: one REST
# read for the window, one search for the notes that do not run out, a call each for the issues it names. A read that
# fails holds nothing.
taken_board_standing() {
  tbs_ttl=${TAKEN_TTL:-86400}; tbs_now=$(date +%s); tbs_since=$(recent_since "$tbs_now")
  [ -n "$tbs_since" ] || return 0
  tbs_jq=".[] | select($TAKEN_NOTE_JQ) | [(.issue_url | split(\"/\") | last), (.created_at | fromdateiso8601), $TAKEN_FIRST_JQ] | @tsv"
  tbs_lines=$(gh api --paginate "repos/{owner}/{repo}/issues/comments?since=$tbs_since&per_page=100" --jq "$tbs_jq" 2>/dev/null) || tbs_lines=
  for tbs_n in $(gh api "search/issues?q=repo:{owner}/{repo}+is:issue+is:open+in:comments+%22Taken+by%22+%22no+round%22+-label:drive&per_page=50" --jq '.items[].number' 2>/dev/null | tr -d '\r'); do
    tbs_lines="$tbs_lines
$(gh api --paginate "repos/{owner}/{repo}/issues/$tbs_n/comments?per_page=100" --jq "$tbs_jq" 2>/dev/null)"
  done
  taken_standing "$tbs_lines" "$tbs_now" "$tbs_ttl"
}

# taken_reason NOTE: the plain line a red or conflicting change whose issue is marked as taken is left without an agent with.
taken_reason() {
  printf 'its issue is marked as taken (%s), so no agent is sent until that note ends\n' "$1"
}

# taken_reds SNAPSHOT PR_LIST STANDING: SNAPSHOT with each red or conflicting change whose closing issue a "Taken by" note
# holds read as waiting, never as owed a fix or merge-main goal (#5847), as claimed_reds does for a live claim: the word
# "waiting" and the reason, naming the note, as the 15th field. STANDING is taken_standing's lines; PR_LIST fields are split
# by \037, number first, closes sixth. A change that is held or already has a word of its own keeps it. Pure.
taken_reds() {
  [ -n "$3" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | TR_LIST=$2 TR_TAKEN=$3 TR_PRE="$(taken_reason "@@")" awk -F'\t' -v OFS='\t' '
    BEGIN {
      n = split(ENVIRON["TR_TAKEN"], c, "\n")
      for (i = 1; i <= n; i++) { split(c[i], f, "\t"); if (f[1] != "") note[f[1]] = f[3] }
      m = split(ENVIRON["TR_LIST"], l, "\n")
      for (i = 1; i <= m; i++) {
        split(l[i], f, "\037"); k = split(f[6], cl, ",")
        for (j = 1; j <= k; j++) if (cl[j] in note) hit[f[1]] = note[cl[j]]
      }
    }
    $1 == "pr" && ($4 == "red" || $5 == "conflicting") && $8 != "yes" && ($2 in hit) && $11 != "fixed" && $11 != "waiting" {
      while (NF < 14) $(NF + 1) = ""
      why = ENVIRON["TR_PRE"]; sub(/@@/, hit[$2], why)
      $11 = "waiting"; $15 = why
    }
    { print }'
}

# plan_red_taken SNAPSHOT PR_LIST: taken_reds with the notes read from the repository. Skipped, with no call, when no open
# change is red or conflicting and unheld.
plan_red_taken() {
  [ -n "$(printf '%s\n' "$1" | awk -F'\t' '$1 == "pr" && ($4 == "red" || $5 == "conflicting") && $8 != "yes" { print "x"; exit }')" ] || { printf '%s\n' "$1"; return 0; }
  prt_s=$(taken_board_standing)
  [ -n "$prt_s" ] || { printf '%s\n' "$1"; return 0; }
  taken_reds "$1" "$2" "$prt_s"
}
