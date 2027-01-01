#!/bin/sh
# The Auto Drive question, put to the builder once (#7047): should rounds of work start by themselves? The drive issue
# keeps the answer in its labels, which a rollover carries to the new issue: drive:auto (on), drive:auto-asked (put,
# no answer yet) and drive:auto-answered (answered, so never asked again).
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/auto-ask.sh" [status|round|on|off]
#   status  (the default) "ask N" when the question is owed on drive issue N, else one line saying why not
#   round   a look with nobody there: puts the question on the drive issue when owed, or applies a reply whose
#           first line is "auto on" or "auto off" from someone who works on the project
#   on|off  records the answer the builder gave in a session, never one an agent chose for them; on also says
#           "starts: ...", what starts a round from this computer, in `wake status`'s words (#7181)
# AUTO_ASK_POST names another poster for the question (the suite's stand-in).
here=$(dirname "$0")
. "$here/auto-lib.sh"
. "$here/round-lib.sh"

asked=drive:auto-asked
answered=drive:auto-answered
mode=${1:-status}
case "$mode" in status|round|on|off) ;; *) echo "auto-ask: say status, round, on or off" >&2; exit 2 ;; esac

line=$(drive_issue_line)
state=$(auto_drive_state "$line")
case "$state" in
  failed) echo "auto-ask: the drive issue could not be read, so nothing is asked or changed; try again" >&2; exit 1 ;;
  none) echo "none: there is no open issue labeled drive yet"; [ "$mode" = status ] || [ "$mode" = round ] || exit 1; exit 0 ;;
esac
issue=${state#* }; auto=${state%% *}
labels=",$(printf '%s\n' "$line" | head -n 1 | cut -f2),"
count=$(printf '%s\n' "$line" | head -n 1 | cut -f3)

has() { case "$labels" in *",$1,"*) return 0 ;; esac; return 1; }
add_label() { gh api -X POST "repos/{owner}/{repo}/issues/$issue/labels" -f "labels[]=$1" >/dev/null 2>&1; }
drop_label() { gh api -X DELETE "repos/{owner}/{repo}/issues/$issue/labels/$(printf '%s' "$1" | sed 's/:/%3A/g')" >/dev/null 2>&1 || true; }

record() {
  if [ "$1" = on ]; then
    add_label drive:auto || { echo "auto-ask: GitHub did not take the label, so Auto Drive is unchanged" >&2; return 1; }
  elif [ "$auto" = on ]; then
    drop_label drive:auto
  fi
  has "$answered" || add_label "$answered" || { echo "auto-ask: GitHub did not take the label that keeps the answer" >&2; return 1; }
  ! has "$asked" || drop_label "$asked"
  echo "recorded: Auto Drive is $1 (issue $issue)"
}

# Whether the switch was ever on: a builder who has used it has answered. Fails when the history cannot be read.
was_on() {
  wo=$(gh api --paginate "repos/{owner}/{repo}/issues/$issue/events?per_page=100" --jq '.[] | select(.event == "labeled" and .label.name == "drive:auto") | .event' 2>/dev/null) || return 2
  [ -n "$wo" ]
}

# The newest "auto on" or "auto off" left by someone who works on the project: "on", "off" or nothing.
reply_word() {
  for page in $(comment_pages "$count"); do
    gh api "repos/{owner}/{repo}/issues/$issue/comments?per_page=100&page=$page" --jq '.[] | select((.author_association // "") | test("^(OWNER|MEMBER|COLLABORATOR)$")) | .body | split("\n")[0]' 2>/dev/null
  done | tr -d '\r' | awk '{ s = tolower($0); gsub(/^[ \t]+|[ \t]*[.!]?[ \t]*$/, "", s); if (s == "auto on") w = "on"; else if (s == "auto off") w = "off" } END { if (w != "") print w }'
}

question="<!-- sipnship-auto-ask -->
Your project can start each round of work by itself, or wait for your reply every time. This is asked once.

**Should your rounds of work start by themselves?**

1. Auto on: each round starts as soon as the one before it has landed. Recommended. Your project keeps moving while you are away.
2. Auto off: each round waits for your reply before anything starts, so you look over every one first.

Reply with the words \`auto on\` or \`auto off\`. A number alone is read as approving work in the latest proposal. The Auto Drive switch in the app does the same.

For rounds to move with nobody there, two other things are needed too: something that starts them (a computer of yours that is on with its listener turned on, which starts one within minutes of an issue being ready or a change landing, or a session left working on the project), and changes that may land by themselves once their checks pass. Your agent can tell you whether both are set up."

# What starts a round from this computer, as `sipnship wake status` says it; nothing when it cannot be said.
starts_line() { node "$here/../../console/cli.js" wake status 2>/dev/null | head -n 1; }

if [ "$mode" = on ] || [ "$mode" = off ]; then
  record "$mode" || exit $?
  [ "$mode" = on ] || exit 0
  said=$(starts_line)
  [ -z "$said" ] || printf 'starts: %s\n' "$said"
  exit 0
fi

if [ "$auto" = on ] || has "$answered"; then
  # Switched on in the app while the question waited: that was the answer.
  if [ "$mode" = round ] && has "$asked"; then add_label "$answered" && drop_label "$asked"; fi
  echo "answered: Auto Drive is $auto (issue $issue)"; exit 0
fi
if has "$asked"; then
  [ "$mode" = round ] || { echo "waiting: the question is on issue $issue and has no answer yet"; exit 0; }
  word=$(reply_word)
  [ -n "$word" ] || { echo "waiting: the question is on issue $issue and has no answer yet"; exit 0; }
  record "$word"; exit $?
fi
was_on; rc=$?
[ "$rc" != 2 ] || { echo "auto-ask: the drive issue's history could not be read, so nothing is asked" >&2; exit 1; }
if [ "$rc" = 0 ]; then
  [ "$mode" != round ] || add_label "$answered" || true
  echo "answered: the switch has been used before (issue $issue)"; exit 0
fi
[ "$mode" = round ] || { echo "ask $issue"; exit 0; }
# The mark goes on first, so a question is never put twice; it comes off again when the question could not be posted.
add_label "$asked" || { echo "auto-ask: GitHub did not take the label, so the question is not put yet" >&2; exit 1; }
if [ -n "${AUTO_ASK_POST:-}" ]; then $AUTO_ASK_POST "$issue" "$question"; rc=$?
else . "$here/app-post-lib.sh"; app_here=$here; app_post_note_text "$issue" "$question"; rc=$?; fi
[ "$rc" = 0 ] || { drop_label "$asked"; echo "auto-ask: the question could not be posted" >&2; exit 1; }
echo "asked: the question is on issue $issue"
