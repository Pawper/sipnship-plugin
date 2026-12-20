#!/bin/sh
# What publish-round.sh does once a started round is on the drive issue. Sourced
# by publish-round.sh, which kept growing past its size limit.

# set_in_progress OPEN
# OPEN is the comma separated issue numbers of the round's units that have no
# pull request. Each gets the In progress state label, over REST, and any other
# state label is taken off; one already In progress is left alone.
set_in_progress() {
  for n in $(printf '%s' "$1" | tr ',' ' '); do
    have=$(gh api "repos/{owner}/{repo}/issues/$n/labels" --jq '.[].name' 2>/dev/null)
    form="state:in-progress"
    printf '%s\n' "$have" | grep -q '^state: ' && form="state: in-progress"
    printf '%s\n' "$have" | grep -qxF "$form" && { echo "#$n: already In progress."; continue; }
    printf '%s\n' "$have" | grep -E '^state: ?' | while IFS= read -r l; do
      enc=$(printf '%s' "$l" | sed 's/:/%3A/g;s/ /%20/g')
      gh api -X DELETE "repos/{owner}/{repo}/issues/$n/labels/$enc" >/dev/null 2>&1
    done
    if gh api -X POST "repos/{owner}/{repo}/issues/$n/labels" -f "labels[]=$form" >/dev/null 2>&1; then echo "#$n: set to In progress."; else echo "#$n: could not set In progress; set it with scripts/state.sh."; fi
  done
}

# same_proposed_comment ROWS JSON
# ROWS is the drive issue's comments, one id<TAB>body a line; JSON is the new round's marker body (the
# same shape publish-round.sh builds). Prints the id of the latest *proposed* round among ROWS (never a
# *started* one) whose unit issues and hold issues are the very same two sets as JSON's, so that comment is
# edited in place rather than a fresh one posted; prints nothing when no such comment exists. Whatever else
# changed between the two — a "why", an area's text, a stall's wording, a pull request, an "after" — is not
# a new fact, only the issues themselves are (#3110).
same_proposed_comment() {
  sp_rows=$1; sp_json=$2
  sp_jsonof() { printf '%s' "$1" | sed 's/.*sipnship-proposal //; s/ -->.*//'; }
  # The "units" array sits between "units":[ and the "looked" field a proposed round always carries next.
  sp_unitsection() { printf '%s' "$1" | sed 's/.*"units":\[//; s/\],"looked":.*//'; }
  # The "held" array sits between "held":[ and whichever of apart/waits/sized/stall comes next, or the end.
  sp_heldsection() { printf '%s' "$1" | sed 's/.*"held":\[//' | sed 's/\],"apart":.*//; s/\],"waits":.*//; s/\],"sized":.*//; s/\],"stall":.*//; s/\]}$//'; }
  # Every issue number inside any "issues":[...] field of that section, sorted and deduped into one set.
  sp_issueset() { printf '%s' "$1" | grep -o '"issues":\[[0-9,]*\]' | sed 's/.*\[//; s/\]//' | tr ',' '\n' | grep -v '^$' | sort -n -u | tr '\n' ',' | sed 's/,$//'; }
  sp_last=$(printf '%s\n' "$sp_rows" | grep -F 'sipnship-proposal {' | grep -vF 'sipnship-proposal {"status":"started"' | tail -n 1)
  [ -n "$sp_last" ] || return 0
  sp_lastjson=$(sp_jsonof "$sp_last"); sp_newjson=$(sp_jsonof "<!-- sipnship-proposal $sp_json -->")
  if [ "$(sp_issueset "$(sp_unitsection "$sp_lastjson")")" = "$(sp_issueset "$(sp_unitsection "$sp_newjson")")" ] \
    && [ "$(sp_issueset "$(sp_heldsection "$sp_lastjson")")" = "$(sp_issueset "$(sp_heldsection "$sp_newjson")")" ]; then
    printf '%s' "$sp_last" | cut -f1
  fi
}

# round_already_posted ROWS JSON
# Succeeds when the latest round on the drive's issue (ROWS, each comment's id, a tab, its body on one line) says
# exactly JSON, with the same counts: a round is posted once, so a second session publishing it, or this one run
# again, adds nothing under any name (#3320).
round_already_posted() {
  [ -n "$1" ] || return 1
  printf '%s\n' "$1" | grep -F 'sipnship-proposal {"status":' | tail -n 1 | grep -qF "sipnship-proposal $2 -->"
}

# round_units_of COMMENT
# The "issues":[...] lists of a round comment's units, in order: what tells a started round published again (an update)
# from one started a second time (#1896).
round_units_of() { printf '%s' "$1" | sed 's/.*sipnship-proposal //; s/ -->.*//' | sed 's/.*"units":\[//; s/\],"held":.*//; s/\]}$//' | grep -o '"issues":\[[0-9,]*\]' | tr '\n' ' '; }

# look_version_of COMMENT: the plugin version a round comment's look ran as ("<!-- sipnship-plugin 0.43.305 -->"), or nothing
# for a comment from before looks said it.
look_version_of() { printf '%s' "$1" | sed -n 's/.*<!-- sipnship-plugin \([0-9][0-9.]*\) -->.*/\1/p' | head -n 1; }

# newer_look_posted ROWS VERSION: succeeds when the latest proposed round on the drive issue (ROWS: id, tab, body on one
# line) was made by a look of a plugin version newer than VERSION. Looks minutes apart from checkouts at different
# versions propose different rounds from the same board; the newer one's round stands, and an older look leaves it
# alone instead of replacing it (#4217).
newer_look_posted() {
  nl_last=$(printf '%s\n' "$1" | grep -F 'sipnship-proposal {' | grep -vF 'sipnship-proposal {"status":"started"' | tail -n 1)
  nl_v=$(look_version_of "$nl_last")
  [ -n "$nl_v" ] && [ -n "$2" ] && [ "$nl_v" != "$2" ] && [ "$(printf '%s\n%s\n' "$nl_v" "$2" | sort -V | tail -n 1)" = "$nl_v" ]
}

# look_version DIR: the version of the plugin this look runs as, from the package file two folders above DIR.
look_version() { sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$1/../../package.json" 2>/dev/null | head -n 1 | tr -d '\r'; }

# skip_for_newer_look ROWS STATUS BODYFILE ISSUE DIR: for a proposed round, says an older look leaves a newer look's
# round as it stands, removes BODYFILE and succeeds; otherwise fails and says nothing.
skip_for_newer_look() {
  [ "$2" = proposed ] && [ -n "$1" ] || return 1
  if newer_look_posted "$1" "$(look_version "$5")"; then rm -f "$3"; echo "A look made by a newer plugin version already proposed the round on #$4; this older look leaves it as it stands."
  elif partial_look_posted "$1" "$(date +%s)"; then rm -f "$3"; echo "This look ran short of time and planned only part of the board; the whole round proposed minutes ago on #$4 stands as it is."
  else return 1; fi
}

# partial_look_posted ROWS NOW: succeeds when this look planned only part of the board (the plan sets PLAN_PARTIAL=yes when it
# cut ready issues or stopped reading for time) and the latest comment of the drive issue's rounds is a proposed round whose
# look was under PARTIAL_KEEP_SECONDS (1800) ago. Which issues a short look reaches depends on the clock, so the rounds
# it makes differ from look to look; a whole look's round stands against it, and two looks reading the same board
# publish the same round (#4217). A round whose time cannot be read, or one older than that, is replaced as before.
partial_look_posted() {
  [ "${PLAN_PARTIAL:-}" = yes ] || return 1
  pl_last=$(printf '%s\n' "$1" | grep -F 'sipnship-proposal {"status":' | tail -n 1)
  case "$pl_last" in *'sipnship-proposal {"status":"proposed"'*) ;; *) return 1 ;; esac
  pl_at=$(printf '%s' "$pl_last" | sed -n 's/.*"looked":"\([^"]*\)".*/\1/p' | head -n 1); [ -n "$pl_at" ] || return 1
  pl_t=$(date -d "$pl_at" +%s 2>/dev/null) || return 1
  [ "$(( ${2:-0} - pl_t ))" -ge 0 ] && [ "$(( ${2:-0} - pl_t ))" -lt "${PARTIAL_KEEP_SECONDS:-1800}" ]
}

# started_elsewhere OPEN_ISSUES (comma list): succeeds when every one is already In progress, so another session started the round (#1844).
started_elsewhere() {
  se_already=0; se_total=0
  for se_n in $(printf '%s' "$1" | tr ',' ' '); do
    se_total=$((se_total + 1))
    gh api "repos/{owner}/{repo}/issues/$se_n/labels" --jq '.[].name' 2>/dev/null | grep -qxE 'state: ?in-progress' && se_already=$((se_already + 1))
  done
  [ "$se_total" -gt 0 ] && [ "$se_already" -eq "$se_total" ]
}

# open_pr_closes: each open pull request as its number, a tab, then the issues its body closes (#5019).
open_pr_closes() {
  gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | "\(.number)\t" + ((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(","))' 2>/dev/null | tr -d '\r'
}
