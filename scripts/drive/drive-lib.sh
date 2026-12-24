#!/bin/sh
# Pure helpers for the project-drive skill. Nothing here runs git or gh;
# plan.sh gathers a snapshot of the project and these turn it into a
# proposal, and a person's reply into the approved part of it. Every
# function takes text and prints text; tests/run.sh covers each with a
# fixture under tests/fixtures/.
#
# A snapshot is one line per fact, tab separated:
#   pr      NUMBER  TITLE  ci(green|red|pending)  merge(mergeable|conflicting|unknown)  class(app|other)  [reds  held(yes|no)]
#           reds is how many times its checks failed, on different commits;
#           held is yes when the queue holds it (a hold label or line)
#           [busy(yes|no)]: yes when its head commit (never a comment) is
#           under 30 minutes old; a busy one gets no agent (a "busy" line)
#           [pending(yes|no)[mainred(none|fixed|waiting)]]: pending is yes when its head commit's checks are still
#           running; a red from an older commit is then neither fixed nor set aside
#   issue   NUMBER  TITLE  state(ready|in-progress|waiting-on-owner|blocked)  owner(yes|no)
#   audit   TEXT            the audit issue's latest comment, one line
#   red     NUMBER          an open red-main issue
#   queue   recent|stale|none

# propose_round SNAPSHOT RUNNERS MAX_AGENTS [SET_ASIDE_AFTER]
# Print the goals this round proposes, one per line, in the order they
# would be pursued: land what is green (as one batch when more than two app
# PRs are green), fix what is red (or set it aside once it has been red
# SET_ASIDE_AFTER times, default 2; 0 never sets aside), bring every pull
# request that conflicts with main up to date (merge-main) unless the queue
# holds it (a held pull request, red or not, is left alone: no agent is sent
# to one a builder is reading), ask about what is the owner's, start
# ready issues up to MAX_AGENTS (RUNNERS bounds nothing: free runners never size a round) less what is in
# progress, set right what the audit flagged, restart a stale queue. The
# last line is a "stop" line saying why the round would end. Nothing here
# is done; a person approves first.
propose_round() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v runners="${2:-2}" -v max_agents="${3:-4}" -v aside="${4:-2}" -v mf=" ${MAINFIX_ISSUES:-} " -v la=" ${LEFT_ALONE_ISSUES:-} " '
    $1 == "pr" && $4 == "green" && $5 == "mergeable" && $8 != "yes" { green[++g] = $2; if ($6 != "other") appgreen++ }
    $1 == "pr" && $4 == "red" && $8 == "yes" { next }
    $1 == "pr" && $4 == "red" {
      # A red from an older commit is not the newest commit failing: while the head commit is under 30
      # minutes old (busy) or its checks are still running (pending), it is neither fixed nor set aside.
      if ($10 == "paused") waiting[++wz] = $2 "\t" $3 "\tit is paused on purpose, so no agent is sent to it until it is resumed"
      else if ($10 == "yes") waiting[++wz] = $2 "\t" $3 "\tits newest commit is still waiting on its checks"
      else if ($9 == "yes") { busy[++bz] = $2 "\t" $3; bw[bz] = ($12 != "" ? $12 "\t" $13 : "") }
      # Reds that came from a test broken on main are not its own: once main is right it needs main merged in, never a fix or a set-aside.
      else if ($11 == "fixed") behind[++bm] = $2 "\t" $3
      else if ($11 == "waiting") waiting[++wz] = $2 "\t" $3 "\t" ($15 != "" ? $15 : "its reds came from a test broken on main, which is not put right yet; it needs main merged in once it is")
      else if (aside > 0 && $7 + 0 >= aside) setaside[++sa] = $2 "\t" $3 "\t(red " ($7 + 0) " times" ($14 != "" ? ": " $14 : "") ")"
      # The reds a fix-pr line names too (#3186): the look already read which commit it is red on, so
      # a dispatched agent brief can carry that rather than sending the agent to discover it again.
      else red[++r] = $2 "\t" $3 ($14 != "" ? "\t" $14 : "")
    }
    $1 == "pr" && $4 != "red" && $5 == "conflicting" && $8 != "yes" {
      if ($9 == "yes") { busy[++bz] = $2 "\t" $3; bw[bz] = ($12 != "" ? $12 "\t" $13 : "") }
      else if ($11 == "waiting") waiting[++wz] = $2 "\t" $3 "\t" ($15 != "" ? $15 : "it waits on something else, so no agent is sent")
      else behind[++bm] = $2 "\t" $3
      next
    }
    $1 == "pr" && ($4 == "pending" || $5 == "conflicting" || $5 == "unknown") && $4 != "red" { waiting_pr++ }
    $1 == "issue" && $4 == "ready" && $5 == "yes" { ask[++k] = $2 "\t" $3 ($6 != "" ? "\t" $6 : "") }
    $1 == "issue" && $4 == "ready" && $5 != "yes" { if (index(mf, " " $2 " ")) lead[++nl] = $2 "	" $3; else tail[++nt] = $2 "	" $3 }
    $1 == "issue" && $4 == "in-progress" { if (index(la, " " $2 " ")) idle_ip++; else inprogress++ }  # only a left-alone change closes it: nobody works on it, no slot (#4819)
    $1 == "issue" && $4 == "waiting-on-owner" { onowner++ }
    $1 == "audit" && $2 != "" { audit = $2 }
    $1 == "red" { redmain = $2 }
    $1 == "queue" { queue = $2 }
    END {
      for (i = 1; i <= nl; i++) ready[++n] = lead[i]; for (i = 1; i <= nt; i++) ready[++n] = tail[i]  # main fixes (MAINFIX_ISSUES) lead
      acted = 0
      if (g > 2 && appgreen > 2) {
        line = "merge-batch"; for (i = 1; i <= g; i++) line = line " " green[i]
        print line; acted++
      } else {
        for (i = 1; i <= g; i++) { print "merge " green[i]; acted++ }
      }
      for (i = 1; i <= r; i++) { print "fix-pr " red[i]; acted++ }
      for (i = 1; i <= sa; i++) { print "set-aside " setaside[i]; acted++ }
      for (i = 1; i <= bm; i++) { print "merge-main " behind[i]; acted++ }
      for (i = 1; i <= bz; i++) {
        split(bw[i], bp, "\t")
        # The real reason and the time: the last push (never a comment or a check), and when an agent goes if nobody is on it.
        print "busy " busy[i] "\t" (bp[1] != "" ? "its last push was at " bp[1] ", so an agent goes at " bp[2] " if nobody is on it (a red change waits 10 minutes from its last push, a conflicting one 30)" : "its last push is recent (a red change waits 10 minutes from its last push, a conflicting one 30); someone is on it"); waiting_pr++
      }
      for (i = 1; i <= wz; i++) { print "busy " waiting[i]; waiting_pr++ }
      for (i = 1; i <= k; i++) { print "ask-owner " ask[i]; acted++ }
      slots = (runners < max_agents) ? runners : max_agents
      slots -= inprogress
      dispatched = 0
      for (i = 1; i <= n && dispatched < slots; i++) { print "dispatch " ready[i]; dispatched++; acted++ }
      if (idle_ip > 0) print "note: " idle_ip " in-progress issue" (idle_ip == 1 ? "" : "s") " sit" (idle_ip == 1 ? "s" : "") " on a change left alone, so nobody is working on " (idle_ip == 1 ? "it" : "them") " and " (idle_ip == 1 ? "it takes" : "they take") " no slot"; if (n > dispatched) print "defer " (n - dispatched) " ready issue(s): the limit on agents is reached this round"
      if (redmain != "") { print "fix-main " redmain; acted++ }
      # Branches left on the remote are a note, never a goal: nothing the drive may do ends one, and the nightly audit keeps reporting them.
      if (audit ~ /^[0-9]+ branch\(es\) are still on the remote after their pull request/) print "note: " audit
      else if (audit != "") { print "audit " audit; acted++ }
      if (queue == "stale") { print "restart-queue"; acted++ }
      if (acted == 0) {
        if (onowner > 0 && n == 0) print "stop: everything left waits on a person"
        else if (waiting_pr > 0 || inprogress > 0) print "stop: work is in flight; nothing to propose until it lands"
        else print "stop: nothing to propose"
      } else {
        print "stop: proposal ready for approval"
      }
    }'
}

# number_proposal LINES
# Give each goal a number for a person to answer with: "1. merge-batch 41 42".
# The defer, hold, landing, busy and stop lines are information, not goals,
# and stay unnumbered.
number_proposal() {
  printf '%s\n' "$1" | awk '
    NF == 0 { next }
    /^(defer |hold |held |landing |busy |note: |stop:)/ { print; next }
    { printf "%d. %s\n", ++n, $0 }'
}

# approved_goals NUMBERED REPLY
# NUMBERED is the output of number_proposal; REPLY is a person'\''s answer:
# "all", "none", a list of numbers ("1 3 4" or "1, 3, 4"), or "all but 2 3".
# Print the approved goal lines without their numbers, in proposal order.
# A reply that names nothing approves nothing, and so does prose that holds a number: only
# the whole reply being all, none, a list of numbers, or all but a list, approves anything.
approved_goals() {
  ag_reply=$(printf '%s' "$2" | tr 'A-Z' 'a-z' | tr -d '\r')
  printf '%s\n' "$1" | awk -v reply="$ag_reply" '
    BEGIN {
      mode = "list"
      if (reply ~ /^[ \t]*all[ \t]*but/) { mode = "allbut"; sub(/^[ \t]*all[ \t]*but/, "", reply) }
      else if (reply ~ /^[ \t]*all([ \t]|$)/) mode = "all"
      else if (reply ~ /^[ \t]*none([ \t]|$)/) mode = "none"
      if (mode == "all" && reply !~ /^[ \t]*all[ \t]*[.!]*[ \t]*$/) mode = "none"
      else if (mode != "all" && mode != "none" && reply !~ /^[ \t]*[0-9]+([ \t,]+(and[ \t]+)?[0-9]+)*[ \t]*[.!]?[ \t]*$/) mode = "none"
      gsub(/[^0-9]+/, " ", reply)
      c = split(reply, nums, " ")
      for (i = 1; i <= c; i++) if (nums[i] != "") picked[nums[i] + 0] = 1
    }
    /^[0-9]+\. / {
      n = $1 + 0
      text = $0; sub(/^[0-9]+\. /, "", text)
      if (mode == "all") print text
      else if (mode == "allbut" && !(n in picked)) print text
      else if (mode == "list" && (n in picked)) print text
    }'
}

# queue_is_stale MTIME NOW LAST_LINE
# "yes" when the newest queue log is older than two hours and its last line
# does not say the queue finished; "no" otherwise, including with no log.
queue_is_stale() {
  case "$1" in ''|*[!0-9]*) echo no; return 0 ;; esac
  case "$2" in ''|*[!0-9]*) echo no; return 0 ;; esac
  if [ $(( $2 - $1 )) -le 7200 ]; then echo no; return 0; fi
  case "$3" in *"queue done"*) echo no ;; *) echo yes ;; esac
}

# owner_decision_hit TEXT PHRASES
# PHRASES is one short phrase per line, the owner'\''s own list of what is
# always theirs. Print the first phrase that appears in TEXT, ignoring
# case, or nothing.
owner_decision_hit() {
  od_text=$(printf '%s' "$1" | tr 'A-Z' 'a-z')
  printf '%s\n' "$2" | tr -d '\r' | while IFS= read -r od_p; do
    [ -n "$od_p" ] || continue
    od_l=$(printf '%s' "$od_p" | tr 'A-Z' 'a-z')
    case "$od_text" in *"$od_l"*) printf '%s\n' "$od_p"; break ;; esac
  done
}

# trim_report TEXT PER_SECTION
# A report is headings (lines ending in a colon) with lines under each.
# Keep every heading; under each, keep at most PER_SECTION lines and say
# how many were cut.
trim_report() {
  printf '%s\n' "$1" | awk -v limit="$2" '
    /:$/ { flush(); print; count = 0; cut = 0; next }
    NF == 0 { next }
    { if (count < limit) { print; count++ } else cut++ }
    END { flush() }
    function flush() { if (cut > 0) printf "(and %d more)\n", cut; cut = 0 }'
}

# run_durations RUNS PATH EVENT
# RUNS is tab-separated lines: status, start epoch, end epoch, workflow path,
# event, head branch. Print the durations of completed runs of that one
# workflow and event, so quick housekeeping workflows never set the pace.
run_durations() {
  printf '%s\n' "$1" | awk -F'\t' -v p="$2" -v e="$3" '$1 == "completed" && $4 == p && $5 == e && $3 > $2 { print $3 - $2 }'
}

# wake_after RUNS START NOW
# How long to wait before looking at a pending pull request again. RUNS is
# the durations in seconds of recent completed CI runs, one per line; START
# is the epoch the pending run began; NOW is the current epoch. Prints the
# median duration plus a minute, less the time already spent, never under
# 60 and never over 1800. Prints nothing when there is no pending run.
wake_after() {
  [ -n "$2" ] || return 0
  printf '%s\n' "$1" | tr -d '\r' | awk -v start="$2" -v now="$3" '
    /^[0-9]+$/ { d[++n] = $1 + 0 }
    END {
      if (n == 0) exit
      for (i = 2; i <= n; i++) { v = d[i]; j = i - 1; while (j > 0 && d[j] > v) { d[j + 1] = d[j]; j-- } d[j + 1] = v }
      med = (n % 2) ? d[(n + 1) / 2] : (d[n / 2] + d[n / 2 + 1]) / 2
      w = int(med + 60 - (now - start))
      if (w < 60) w = 60
      if (w > 1800) w = 1800
      print w
    }'
}

type gitb >/dev/null 2>&1 || gitb() { if command -v timeout >/dev/null 2>&1; then timeout -k 5 "${GIT_BOUND_SECONDS:-120}" git "$@"; else git "$@"; fi; }

# plugin_published_latest: the newest version (X.Y.Z) among the public plugin repository's tags, or nothing. PLUGIN_PUBLISHED_TAGS, when set (even empty), is the list in place of asking GitHub: the session brief passes what its background read cached so it makes no network call, and the tests pass theirs.
plugin_published_latest() {
  if [ -n "${PLUGIN_PUBLISHED_TAGS+x}" ]; then pp_list=$PLUGIN_PUBLISHED_TAGS; else pp_list=$(gh api "repos/Pawper/sipnship-plugin/tags?per_page=30" --jq '.[].name' 2>/dev/null || true); fi
  printf '%s\n' "$pp_list" | tr -d '\r' | sed 's/^plugin-//; s/^v//' | awk -F. 'NF == 3 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1
}
# plugin_version_commit VERSION REF FILE: the newest commit on REF whose FILE names VERSION as its version field, or nothing.
plugin_version_commit() {
  gitb log --format=%H -G'"version"' "$2" -- "$3" 2>/dev/null | while read -r pv_h; do
    pv_v=$(gitb show "$pv_h:$3" 2>/dev/null | sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    if [ "$pv_v" = "$1" ]; then echo "$pv_h"; break; fi
  done
}

# plugin_publishing_version: the version (X.Y.Z) of a plugin release whose publishing is queued or under way right now (the Plugin release workflow, run on the tag plugin-vX.Y.Z), or nothing. PLUGIN_PUBLISHING, when set (even empty), stands in for the read, for the tests (#3976).
plugin_publishing_version() {
  if [ -n "${PLUGIN_PUBLISHING+x}" ]; then printf '%s\n' "$PLUGIN_PUBLISHING" | tr -d '\r' | sed 's/^plugin-//; s/^v//' | head -n 1; return 0; fi
  gh api "repos/{owner}/{repo}/actions/workflows/plugin-release.yml/runs?per_page=5" --jq '.workflow_runs[] | select(.status == "queued" or .status == "in_progress" or .status == "waiting" or .status == "pending") | .head_branch' 2>/dev/null | tr -d '\r' | sed 's/^plugin-//; s/^v//' | awk -F. 'NF == 3 && $1 ~ /^[0-9]+$/' | head -n 1
}

# plugin_unreleased_count [REF]
# How many commits touching plugin/ landed on REF (default main, else HEAD)
# since the commit that last changed the version field of
# plugin/.claude-plugin/plugin.json. That commit is the last release. This
# reads only this repository's history, so it works when no release tag
# exists locally (tags live on the separate public repository). Prints
# nothing when there is no plugin/ folder or no version history.
plugin_unreleased_count() {
  pu_file=plugin/.claude-plugin/plugin.json
  [ -f "$pu_file" ] || return 0
  pu_ref=${1:-main}
  git rev-parse --verify -q "$pu_ref" >/dev/null 2>&1 || pu_ref=HEAD
  pu_rel=$(gitb log -1 --format=%H -G'"version"' "$pu_ref" -- "$pu_file" 2>/dev/null)
  [ -n "$pu_rel" ] || return 0
  # Count from the commit of the newest release the public repository really has, not the last version bump: a release that landed and did not publish, or one cut before a change landed, is not one users have (#4625). Matched by version; when the public tags cannot be read, are empty, or name no version this history holds, today's count stands, with a note.
  pu_pub=$(plugin_published_latest); pu_from=
  [ -z "$pu_pub" ] || pu_from=$(plugin_version_commit "$pu_pub" "$pu_ref" "$pu_file")
  # A release whose publishing is still under way counts as published for this question, so what it carries is not proposed again (#3976).
  pu_ing=$(plugin_publishing_version)
  if [ -n "$pu_ing" ]; then pu_ingc=$(plugin_version_commit "$pu_ing" "$pu_ref" "$pu_file"); [ -z "$pu_ingc" ] || pu_from=$pu_ingc; fi
  if [ -n "$pu_from" ]; then
    gitb rev-list --count --invert-grep -E --grep='^Release (the )?plugin as ' "$pu_from..$pu_ref" -- plugin/ 2>/dev/null
    return 0
  fi
  echo "plugin_unreleased_count: the public release could not be matched, so the count starts from the last version change here." >&2
  gitb rev-list --count "$pu_rel..$pu_ref" -- plugin/ 2>/dev/null
}

# next_patch VERSION
# 0.23.7 -> 0.23.8. Prints nothing for anything not X.Y.Z.
next_patch() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F. 'NF == 3 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ { printf "%s.%s.%d\n", $1, $2, $3 + 1 }'
}

# open_release_pr FACTS PULLS VERSION
# FACTS are board-now.sh's lines, PULLS "NUMBER<TAB>HELD<TAB>CLOSES" per open
# pull request (pull_link_row). Prints the number of an open pull request that
# already carries the release of VERSION (the version release_goal would
# propose), or nothing: one that changes plugin/.claude-plugin/plugin.json or
# is called a plugin release, and names VERSION in its title or branch, or one
# that closes an issue whose title names VERSION for the plugin or a release.
open_release_pr() {
  [ -n "$3" ] || return 0
  { printf '%s\n' "$2" | sed 's/^/L\t/'; printf '%s\n' "$1" | sed 's/^/F\t/'; } | tr -d '\r' | awk -F'\t' -v v="$3" '
    function named(s,   i, c) {
      i = index(s, v); if (!i) return 0
      c = substr(s, i + length(v), 1)
      return c !~ /[0-9]/ && !(c == "." && substr(s, i + length(v) + 1, 1) ~ /[0-9]/)
    }
    function releasey(s) { return tolower(s) ~ /(plugin|release)/ }
    $1 == "L" && $2 != "" { k = split($4, a, ","); for (i = 1; i <= k; i++) if (a[i] != "") pr_of[a[i]] = pr_of[a[i]] " " $2 }
    $1 == "F" && $2 == "pr" && !found {
      if (named($4 " " $7) && (releasey($4) || $8 ~ /plugin\/\.claude-plugin\/plugin\.json/)) { print $3; found = 1 }
    }
    $1 == "F" && $2 == "issue" && !found {
      if (named($4) && releasey($4) && ($3 in pr_of)) { s = pr_of[$3]; sub(/^ /, "", s); sub(/ .*/, "", s); print s; found = 1 }
    }'
}

# add_goal ROUND LINE
# Put one more goal into a propose_round result, before its defer and stop
# lines, and make the stop line say a proposal is ready.
add_goal() {
  printf '%s\n' "$1" | awk -v goal="$2" '
    !done && /^(defer|stop:)/ { print goal; done = 1 }
    /^stop: (nothing to propose|everything left waits|work is in flight)/ { print "stop: proposal ready for approval"; next }
    { print }
    END { if (!done) print goal }'
}
