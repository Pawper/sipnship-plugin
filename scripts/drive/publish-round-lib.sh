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
    if gh api -X POST "repos/{owner}/{repo}/issues/$n/labels" -f "labels[]=$form" >/dev/null 2>&1; then echo "#$n: set to In progress."; else echo "#$n: could not set In progress; set it with: sh scripts/state.sh PROJECT_NUMBER OWNER $n \"In progress\""; fi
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

# published_units BODIES: the issues of each unit of every started round among BODIES (comment bodies, one a line),
# one unit a line, spaced; BODIES cut to its last started round gives that round's units.
published_units() {
  printf '%s\n' "$1" | grep -F 'sipnship-proposal {"status":"started"' | while IFS= read -r pu_row; do
    round_units_of "$pu_row" | tr ' ' '\n' | sed -n 's/^"issues":\[\([0-9,]*\)\]$/\1/p' | tr ',' ' '
  done
}

# only_standing ROUND STARTED EVER: succeeds when every unit line of ROUND is one already published as started and
# is one already published, and at least one carries a pr:, so publishing it starts nothing: an update (#5814). A unit
# still running with no pr yet may stand beside the one given its pr (#6174).
only_standing() {
  os_units=$(printf '%s\n' "$1" | tr -d '\r' | grep -E '^[[:blank:]]*unit:')
  [ -n "$os_units" ] || return 1
  printf '%s\n' "$os_units" | OS_EVER="$3
$2" awk '
    BEGIN { m = split(ENVIRON["OS_EVER"], rows, "\n") }
    {
      if ($0 ~ /\|[ \t]*pr:[ \t]*#?[0-9]/) withpr = 1
      s = $0; sub(/^[^:]*:/, "", s); sub(/\|.*/, "", s); gsub(/[#,]/, " ", s); n = split(s, x, " "); found = 0
      for (k = 1; k <= m && !found; k++) { all = (n > 0); for (i = 1; i <= n; i++) if (index(" " rows[k] " ", " " x[i] " ") == 0) all = 0; if (all) found = 1 }
      if (!found) { bad = 1; exit }
    }
    END { exit (bad || !withpr) ? 1 : 0 }'
}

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

# refused_as_older PLANTEXT: succeeds when the plan's publish was refused because a newer plugin version had proposed.
refused_as_older() { printf '%s\n' "$1" | grep -q '^published: A look made by a newer plugin version '; }

# moved_end LINE VERSION: when the update step's LINE says the copy running this look (VERSION) was replaced by another,
# says the next look acts and ends this one with nothing started (#7046). A look run from any other copy goes on.
moved_end() {
  [ -n "$2" ] || return 0
  case "$1" in "plugin: moved from $2 to "*) ;; *) return 0 ;; esac
  me_why="the plugin moved from $2 to ${1##* to } during this look, so it starts nothing and the next look acts with the new copy"
  : > .scratch/drive/started-goals.txt 2>/dev/null || true
  echo "nothing: $me_why"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "start=no" >> "$GITHUB_OUTPUT"; echo "why=$me_why" >> "$GITHUB_OUTPUT"; fi
  exit 0
}

# plugin_update_step DIR: the look's first step (DIR is this folder): the plugin is brought up to the published version and
# the step's one line said; a look whose own copy was replaced ends there, so nothing is judged by older scripts (#7046).
# Needs look_step (look-steps-lib.sh).
plugin_update_step() {
  pu_line=$(look_step "the plugin update" 60 "${WAKE_UPDATE:-$1/../release/update-if-behind.sh}" 2>/dev/null | tail -n 1)
  [ -z "$pu_line" ] || echo "$pu_line"
  moved_end "$pu_line" "$(look_version "$1")"
}

# look_version DIR: the version of the plugin this look runs as, from the package file two folders above DIR.
look_version() { sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$1/../../package.json" 2>/dev/null | head -n 1 | tr -d '\r'; }

# standing_round_keep ROWS ROUNDFILE DIR: the plan's local round file (.scratch/drive/round.txt) after a look that
# left the standing round in place. The drive copies its unit lines when it publishes the round as started, so the file
# holds the round that stands, the one approval names, never the plan that was not published (#5697). The look's own
# file is kept beside it as round.unpublished.txt. A standing round that cannot be read back leaves no round.txt.
standing_round_keep() {
  case "$2" in *.scratch/drive/round.txt) ;; *) return 0 ;; esac
  mv -f "$2" "${2%.txt}.unpublished.txt" 2>/dev/null || return 0
  sk_row=$(printf '%s\n' "$1" | grep -F 'sipnship-proposal {' | grep -vF 'sipnship-proposal {"status":"started"' | tail -n 1)
  if printf '%s\n' "$sk_row" | node "$3/standing-round.js" > "$2.$$" 2>/dev/null; then mv -f "$2.$$" "$2"; fi
}

# skip_for_newer_look ROWS STATUS BODYFILE ISSUE DIR [ROUNDFILE]: for a proposed round, says an older look leaves a newer look's
# round as it stands, removes BODYFILE and succeeds; otherwise fails and says nothing.
skip_for_newer_look() {
  [ "$2" = proposed ] && [ -n "$1" ] || return 1
  if newer_look_posted "$1" "$(look_version "$5")"; then rm -f "$3"; echo "A look made by a newer plugin version already proposed the round on #$4; this older look leaves it as it stands, approves nothing from its own plan, and the next look on the newer copy acts."
    standing_round_keep "$1" "${6:-}" "$5"; own_plan_set_aside "${6:-}"
  elif unread_over_standing "$1" "${6:-}"; then rm -f "$3"; echo "This look did not read the work in flight, so it starts nothing of its own; the round proposed minutes ago on #$4 stands as it is."
    standing_round_keep "$1" "${6:-}" "$5"; own_plan_set_aside "${6:-}"
  elif partial_look_posted "$1" "$(date +%s)" && ! standing_unit_waits "$1" "${6:-}"; then rm -f "$3"; echo "This look ran short of time and planned only part of the board; the whole round proposed minutes ago on #$4 stands as it is."
    standing_round_keep "$1" "${6:-}" "$5"
  else return 1; fi
}

# unread_over_standing ROWS ROUNDFILE: this look starts nothing because it read nothing of the work in flight, and a
# round that starts something was proposed minutes ago: that one stands, so its free units still start (#7250).
unread_over_standing() {
  grep -qE 'this look (could not read|ran short of time before it read) what is already' "$2" 2>/dev/null && ! grep -q '^unit:' "$2" || return 1
  printf '%s\n' "$1" | grep -F 'sipnship-proposal {"status":' | tail -n 1 | grep -q '"units":\[{' && PLAN_PARTIAL=yes partial_look_posted "$1" "$(date +%s)"
}

# standing_unit_waits ROWS ROUNDFILE: succeeds when this look's round file holds, for a wait, a mark or a pause, an
# issue the latest proposed round names as a unit. The approval would refuse that unit, so the round does not stand: this
# look's own replaces it (#7164). A hold for what the look could not read says nothing of the unit and leaves the round.
standing_unit_waits() {
  sw_held=" $(tr -d '\r' < "$2" 2>/dev/null | grep -E '^hold:[^|]*\|[[:blank:]]*why: (Waits for |Waits on your |Marked as taken: |Paused on purpose|After: )' | sed 's/^hold://; s/|.*//' | tr ',#\n' '   ') "
  for sw_n in $(marker_units "$1" proposed | cut -f1 | tr ',' ' '); do
    case "$sw_held" in *" $sw_n "*) return 0 ;; esac
  done
  return 1
}

# own_plan_set_aside ROUNDFILE: after a look refused as older (#7046), nothing its own plan kept is left for the approval:
# its goals that are not starts are emptied, and its holds are replaced by those of the standing round, which
# standing_round_keep has just written to ROUNDFILE, so a piece that round holds back is not started.
own_plan_set_aside() {
  case "$1" in *.scratch/drive/round.txt) ;; *) return 0 ;; esac
  op_dir=${1%/*}
  : > "$op_dir/plan-goals.txt" 2>/dev/null
  { [ ! -f "$1" ] || tr -d '\r' < "$1"; } | awk -F'|' '
    /^hold:/ {
      why = "no reason given"; for (i = 2; i <= NF; i++) if ($i ~ /^ *why: /) { why = $i; sub(/^ *why: /, "", why); sub(/ +$/, "", why) }
      nums = $1; sub(/^hold:/, "", nums); n = split(nums, a, /[ ,#]+/)
      for (i = 1; i <= n; i++) if (a[i] != "") printf "hold %s\t\t%s\n", a[i], why
    }' > "$op_dir/plan-holds.txt" 2>/dev/null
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

type gitb >/dev/null 2>&1 || gitb() { if command -v timeout >/dev/null 2>&1; then timeout -k 5 "${GIT_BOUND_SECONDS:-120}" git "$@"; else git "$@"; fi; }

# claim_token_of ISSUE DIR: the token of the live claim holding the issue, or nothing. DIR is this folder.
claim_token_of() { sh "$2/claim.sh" "$1" holder 2>/dev/null | head -n 1 | cut -f1; }

# claims_held OPEN_ISSUES TOKENS DIR: succeeds when this run's claims (TOKENS, spaced) hold every one of the issues
# (comma list), so their In progress is this run's own work and no other session's (#5217).
claims_held() {
  [ -n "$(printf '%s' "$2" | tr -d ' ')" ] || return 1
  for ch_n in $(printf '%s' "$1" | tr ',' ' '); do
    ch_t=$(claim_token_of "$ch_n" "$3")
    [ -n "$ch_t" ] || return 1
    case " $2 " in *" $ch_t "*) ;; *) return 1 ;; esac
  done
}

# set_in_progress_claimed OPEN TOKENS DIR: for a started round published again as an update, sets In progress each of
# the issues (comma list) that is still Ready and whose live claim is this run's own (TOKENS), so a next piece of a
# unit already started does not wait Ready while its new agent works (#6619). Any other issue is left as it is.
set_in_progress_claimed() {
  [ -n "$(printf '%s' "$2" | tr -d ' ')" ] || return 0
  for sc_n in $(printf '%s' "$1" | tr ',' ' '); do
    gh api "repos/{owner}/{repo}/issues/$sc_n/labels" --jq '.[].name' 2>/dev/null | grep -qxE 'state: ?ready' || continue
    claims_held "$sc_n" "$2" "$3" || continue
    set_in_progress "$sc_n"
  done
}

# work_running ISSUE OPEN_PRS DIR: succeeds when somebody's work on the issue shows: a live claim, an open pull request
# that closes it, or a branch named for it whose work has not ended (claim_busy_reason).
work_running() {
  [ -z "$(claim_token_of "$1" "$3")" ] || return 0
  wr_branches=$( { gitb ls-remote --heads origin "issue-$1" "issue-$1-*" "fix-$1" 2>/dev/null | sed 's#.*refs/heads/##'; gitb branch --list "issue-$1" "issue-$1-*" "fix-$1" 2>/dev/null | sed 's/^[*+ ]*//'; } | tr -d '\r' | sort -u )
  wr_prs=""
  for wr_b in $wr_branches; do
    wr_prs="$wr_prs$(gh api "repos/{owner}/{repo}/pulls?head={owner}:$wr_b&state=all&per_page=100" --jq '.[] | [.head.ref, .state, ((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(","))] | @tsv' 2>/dev/null)
"
  done
  [ -n "$(claim_busy_reason "$1" "$2" "$wr_branches" "$wr_prs")" ]
}

# without_idle_carried OPEN GIVEN ROUND OPEN_PRS DIR
# OPEN is the comma list of issues about to be set In progress; GIVEN the round file as given; ROUND the same with the
# running round's units added after its own (keep_running_units). Prints OPEN without the issues of each added unit
# nobody is working on, so an issue set back to Ready keeps that State (#5223). One issue at work keeps its whole unit.
without_idle_carried() {
  wc_given=$(printf '%s\n' "$2" | tr -d '\r' | grep -cE '^[[:blank:]]*unit:')
  wc_added=$(printf '%s\n' "$3" | tr -d '\r' | grep -E '^[[:blank:]]*unit:' | tail -n +"$((wc_given + 1))" | sed 's/^[^:]*://; s/|.*//' | tr -d '#' | tr ',' ' ')
  wc_idle=""
  while IFS= read -r wc_unit; do
    [ -n "$wc_unit" ] || continue
    wc_on=no
    for wc_n in $wc_unit; do
      case ",$1," in *",$wc_n,"*) ;; *) continue ;; esac
      if work_running "$wc_n" "$4" "$5"; then wc_on=yes; break; fi
    done
    [ "$wc_on" = yes ] || wc_idle="$wc_idle $wc_unit"
  done <<WC_END
$wc_added
WC_END
  printf '%s' "$1" | tr ',' '\n' | awk -v idle="$wc_idle" 'BEGIN { n = split(idle, a, " "); for (i = 1; i <= n; i++) skip[a[i]] = 1 } $1 != "" && !($1 in skip)' | tr '\n' ',' | sed 's/,$//'
}

# round_head STATUS AGENTS WAITING HELD [STALL]: the round comment's first line, left in head; its count of agents in words in agents.
round_head() {
  status=$1; count=$2; waiting=$3; nheld=$4
  agents="$count agent"; [ "$count" = 1 ] || agents="${agents}s"; [ "$count" != 0 ] || [ "$status" != started ] || agents="no agent"; wait_say=""; [ "${waiting:-0}" -le 0 ] || wait_say=", $waiting change$([ "$waiting" = 1 ] || echo s) waiting to land"  # a change whose agent has left is waiting in the line, never an agent at work (#4003)
  if [ "$status" = started ]; then head="Round started: $agents at work$wait_say."
  elif [ "$count" = 0 ] && [ "$nheld" = 0 ]; then head="Proposed next round: nothing to start; your drive looked and found no ready work."
  elif [ "$count" = 0 ] && [ -n "${5:-}" ]; then head="Proposed next round: nothing starts; $5."
  elif [ "$count" = 0 ]; then head="Proposed next round: nothing starts yet, $nheld held back."
  else head="Proposed next round: $agents."; fi
}

# round_rows ISSUE COUNT AREAS: the drive issue's newest comments (COUNT comments in all), each its id, a tab, then its
# body on one line. A round on none of AREAS, a sample a test run posted, is left out (#5850, areas-lib.sh).
round_rows() {
  rr_all=""
  for rr_page in $(comment_pages "$2"); do
    rr_all="${rr_all}$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100&page=$rr_page" --jq '.[] | "\(.id)\t" + (.body | gsub("[\r\n]+"; " "))' 2>/dev/null)
"
  done
  without_sample_rounds "$3" "$rr_all"
}
