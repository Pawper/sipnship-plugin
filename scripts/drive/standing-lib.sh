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

# A project's first look changes no issue's State before the builder has seen what it would change (#7291): it lists
# the moves in one question on the drive issue, and they stay unmade until the builder writes "move them" there.

# first_look_due COMMENTS: success when the drive issue's comments hold no started round and no earlier question of
# this kind, so nothing the drive would move has been seen yet. Pure.
first_look_due() {
  case "$1" in *'<!-- sipnship-first-look '*|*'sipnship-proposal {"status":"started"'*) return 1 ;; esac
}

# first_look_kept COMMENTS: the issues the first look asked about and the builder has not said to move, spaced.
# COMMENTS are "created_at<TAB>login<TAB>body" lines, a body's newlines written as the two characters \n. Pure.
first_look_kept() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    index($3, "<!-- sipnship-first-look ") { s = $3; sub(/.*<!-- sipnship-first-look /, "", s); sub(/ *-->.*/, "", s); kept = s; next }
    { b = tolower($3); sub(/\\n.*/, "", b); if (b ~ /^[ \t]*move them[ \t]*[.!]*[ \t]*$/) kept = "" }
    END { print kept }'
}

# first_look_without LINES NUMBERS: the `stale` lines of LINES but those of an issue among NUMBERS (spaced). Pure.
first_look_without() {
  printf '%s\n' "$1" | awk -F'\t' -v kept=" $2 " '$1 == "stale" && !index(kept, " " $2 " ")'
}

# first_look_list STALE: one plain line for each move the look would make.
first_look_list() {
  printf '%s\n' "$1" | awk -F'\t' '$1 != "stale" { next }
    $3 == "waiting" { printf "- %s (#%s): from In progress to Waiting on you, because its change is held for you to read.\n", $5, $2; next }
    { printf "- %s (#%s): from In progress to Ready, because no agent looks to be on it.\n", $5, $2 }'
}

# first_look_ask NUMBERS LIST: the question posted once on the drive issue. The first line names the issues, so a
# later look knows which ones were asked about.
first_look_ask() {
  printf '<!-- sipnship-first-look %s -->\n' "$1"
  printf 'This is my first look at your project, and I have not moved anything.\n\nThese are the moves I would make:\n\n%s\n\n' "$2"
  printf 'Should these move?\n\n'
  printf '1. Leave them: they stay exactly where you put them, and rounds go on with your other work. Recommended. Nothing you are tracking changes under you.\n'
  printf '2. Move them: write the words "move them" as a comment here, and the next look moves them as listed.\n'
}

# first_look_gate COMMENTS DRIVE_LINE: takes out of the shell's own `stale` what the builder has not yet seen, or has
# not said to move. On the first look that would move something, it lists the moves and asks once; a dry run, and a
# project with no drive issue to ask on, only list them.
first_look_gate() {
  fl_nums=$(printf '%s\n' "$stale" | awk -F'\t' '$1 == "stale" && !seen[$2]++ { printf "%s%s", (n++ ? " " : ""), $2 }')
  [ -n "$fl_nums" ] || return 0
  if first_look_due "$1"; then
    fl_list=$(first_look_list "$stale")
    printf 'first look: this is the first look here, so no issue is moved. It would make these moves:\n%s\n' "$fl_list"
    fl_drive=$(printf '%s\n' "$2" | head -n 1 | cut -f1)
    case "$fl_drive" in
      ''|*[!0-9]*) ;;
      *) [ "${PLAN_PUBLISH:-yes}" = no ] || app_post_note_text "$fl_drive" "$(first_look_ask "$fl_nums" "$fl_list")" "the drive" \
           || echo "first look: could not put the question on the drive issue; the next look tries again." >&2 ;;
    esac
    stale=""
    return 0
  fi
  fl_kept=$(first_look_kept "$1")
  [ -z "$fl_kept" ] || stale=$(first_look_without "$stale" "$fl_kept")
}
