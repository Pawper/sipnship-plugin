#!/bin/sh
# A question about a held change ends when the change does (#6102). The ask a script leaves on an issue
# (held_ask, marked "<!-- sipnship-held-ask #N -->") asks whether pull request N should go in. Once that
# pull request has landed or was closed, nobody can answer it, so the plan withdraws it in the same look:
# it says so on the issue, holds nothing on it, and moves an issue still Waiting on you back to Ready.
# Sourced by plan.sh, after left-lib.sh, stale-lib.sh, stale-hold-lib.sh and app-post-lib.sh. REST only.

# held_over_pull NOTES: NOTES one comment a line, oldest first, "\n" inside one (as stale_comments_now reads
# them). Prints N when the newest open ask on the issue is the one about held pull request N; nothing when
# the newest ask is another question or steps for the owner, or has been answered. Pure.
held_over_pull() {
  [ "$(ask_open_in "$1")" = yes ] || return 0
  printf '%s\n' "$1" | awk '
    index($0, "<!-- sipnship-held-ask #") || index($0, "Recommended.") || $0 ~ /^[ \t]*Instructions:/ {
      pr = ""; if (match($0, /<!-- sipnship-held-ask #[0-9]+ -->/)) { pr = substr($0, RSTART, RLENGTH); gsub(/[^0-9]/, "", pr) }
    }
    END { print pr }'
}

# held_over_gone PULL: success when GitHub says the pull request is closed: merged, or closed as the queue
# leaves one that landed in a batch, or let go. An open one, and one that could not be read, is not gone.
held_over_gone() {
  [ "$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .state 2>/dev/null | tr -d '\r')" = closed ]
}

# held_over_words PULL: the withdrawal, in the words ask_open and the dashboard read as "nothing is asked".
held_over_words() {
  printf 'Nothing is asked of you now. The earlier question, whether a change should go into your project, is withdrawn: that change (pull request #%s) has since landed or been closed.\n' "$1"
}

# held_over_withdraw ISSUE PULL: says so on the issue. A dry run writes nothing.
held_over_withdraw() {
  [ "${PLAN_PUBLISH:-yes}" != no ] || return 0
  app_post_note_text "$1" "$(held_over_words "$2")" "the drive" \
    || echo "held question: could not say on #$1 that its question is over; the next look tries again." >&2
}

# held_over_ready DIR: DIR holds each ready issue's comments as plan_ready_read left them (DIR/NUMBER, with
# DIR/NUMBER.ok once read). A question that is over is withdrawn, and the withdrawal added to what was
# read, so the issue is placed in this same look.
held_over_ready() {
  for hov_ok in "$1"/*.ok; do
    [ -f "$hov_ok" ] || continue
    hov_f=${hov_ok%.ok}; hov_n=${hov_f##*/}
    hov_pr=$(held_over_pull "$(cat "$hov_f" 2>/dev/null)")
    [ -n "$hov_pr" ] && held_over_gone "$hov_pr" || continue
    held_over_withdraw "$hov_n" "$hov_pr"
    held_over_words "$hov_pr" >> "$hov_f"
  done
}

# held_over_waiting FACTS: the issues still Waiting on you whose question is over, one
# "stale<TAB>ISSUE<TAB>approved<TAB>PULL<TAB>TITLE" line each, the shape stale_facts and stale_snapshot read
# to show such an issue as Ready. A read that fails says nothing.
held_over_waiting() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "issue" && ("," tolower($4) ",") ~ /,(state: ?)?waiting[- ]on[- ]owner,/ { print $2 "\t" $3 }' \
    | while IFS="	" read -r how_n how_t; do
      how_c=$(stale_comments_now "$how_n" </dev/null | tr -d '\r') || continue
      how_pr=$(held_over_pull "$how_c")
      [ -n "$how_pr" ] && held_over_gone "$how_pr" </dev/null || continue
      printf 'stale\t%s\tapproved\t%s\t%s\n' "$how_n" "$how_pr" "$how_t"
    done
}

# held_over_drop GOALS LINES: GOALS without what was proposed about the question of an issue named in LINES,
# read before the question was withdrawn: marking it waiting, mending its ask, or asking it.
held_over_drop() {
  printf '%s\n' "$1" | HOD=$2 awk 'BEGIN { n = split(ENVIRON["HOD"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); if (f[1] == "stale") gone[f[2]] = 1 } }
    ($1 == "mark-waiting" || $1 == "ask-fix" || $1 == "unasked") { k = $2; sub(/[^0-9].*/, "", k); if (k in gone) next }
    { print }'
}

# held_over_apply LINES: says each one, withdraws its question and sets the issue Ready. A dry run only says.
held_over_apply() {
  printf '%s\n' "$1" | while IFS="	" read -r hoa_k hoa_n hoa_kind hoa_pr hoa_t; do
    [ "$hoa_k" = stale ] || continue
    printf 'stale: #%s "%s" waited on you about pull request #%s, which has since landed or been closed; nothing is asked any more, and it is back to Ready.\n' "$hoa_n" "$hoa_t" "$hoa_pr"
    held_over_withdraw "$hoa_n" "$hoa_pr" </dev/null
    [ "${PLAN_PUBLISH:-yes}" = no ] || stale_put_state "$hoa_n" waiting-on-owner ready </dev/null
  done
}
