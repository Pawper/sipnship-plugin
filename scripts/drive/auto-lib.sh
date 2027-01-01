#!/bin/sh
# Auto Drive and the drive issue: how the scripts find the open issue labeled drive and read its state.
# Sourced after drive-lib.sh by plan.sh, approval.sh, handoff.sh and work-requests.sh. Pure but for drive_issue_line.

# auto_drive_state LINE
# Auto Drive, read from the open issue labeled drive: LINE is that issue as
# one REST call gives it, "NUMBER<tab>LABEL,LABEL,..." (empty when there is
# no drive issue). Prints "on NUMBER" when the issue carries drive:auto,
# "off NUMBER" when it does not, and "none" when there is no drive issue.
# On is a standing approval: the drive starts the next round by itself when
# the current one lands. Off, it posts the proposal and waits for a reply.
auto_drive_state() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $1 == "lookup-failed" { failed = 1; next }
    !seen && $1 ~ /^[0-9]+$/ {
      seen = 1; on = "off"
      n = split($2, l, ",")
      for (i = 1; i <= n; i++) if (l[i] == "drive:auto") on = "on"
      print on " " $1
    }
    END { if (!seen) print (failed ? "failed" : "none") }'
}

# drive_issue_line
# The drive issue as the one REST call gives it (AUTO_DRIVE_QUERY below), or the
# single word "lookup-failed" when the call itself failed, which auto_drive_state
# reads as "failed": a failed lookup is never taken for "there is no drive issue".
drive_issue_line() {
  ir_late_at=; ir_must=yes  # a start needs it: read however late the plan is (#7215); every caller takes this in its own subshell
  di_out=$(gh api "$AUTO_DRIVE_QUERY" --jq "$AUTO_DRIVE_JQ" 2>/dev/null) || { echo lookup-failed; return 0; }
  printf '%s\n' "$di_out" | tr -d '\r'
}

# auto_line STATE
# The plan's last proposal line about Auto Drive, from auto_drive_state's
# output: what the round does with the proposal.
auto_line() {
  case "$1" in
    on\ *) printf 'auto drive: on (issue %s); approval is standing, so pursue the proposal once the current round has landed\n' "${1#on }" ;;
    off\ *) printf 'auto drive: off (issue %s); post the proposal on the drive issue and wait for a reply\n' "${1#off }" ;;
    failed) printf 'auto drive: not known; the lookup of the drive issue failed (it may still exist), so try the round again or ask in the session\n' ;;
    *) printf 'auto drive: off; there is no open issue labeled drive, so ask in the session\n' ;;
  esac
}

# drive_closed_say PLAN_TEXT
# The plain sentence for a look whose plan found no open drive issue (its auto line is the "no open issue labeled drive" one,
# never "not known", which is a failed read): nothing can be published, so nothing is approved and no dispatch starts from
# an older proposal, and the drive issue must be reopened (or one labeled drive filed). Nothing otherwise (#5034).
drive_closed_say() {
  printf '%s\n' "$1" | grep -q '^auto drive: off; there is no open issue labeled drive' || return 0
  printf 'nothing: the drive issue is closed (no open issue is labeled drive), so no round could be published and no goal from an older proposal is started; reopen the drive issue, or file one labeled drive, and the next look goes on\n'
}

# The one REST call that reads it: the open issue labeled drive, its number,
# its labels and its comment count, in the shape auto_drive_state reads
# (the count, a third field, tells approval.sh which pages are newest).
# Oldest first (#3128): if two issues ever carry the drive label at once -- a
# few minutes' overlap in a rollover, or an accidental extra -- the older is
# the one the service itself keeps (one drive issue at a time,
# ./drive-issue.ts's olderDriveIssue), and every script reading the drive
# issue reads the same one it does, never whichever happened to be labeled
# last.
AUTO_DRIVE_QUERY='repos/{owner}/{repo}/issues?labels=drive&state=open&sort=created&direction=asc&per_page=1'
AUTO_DRIVE_JQ='.[0] // empty | [(.number | tostring), ([.labels[].name] | join(",")), (.comments | tostring)] | @tsv'

# standing_issue LABELS
# "yes" when the labels (comma separated) are the drive issue's or the audit issue's:
# the two standing issues are the drive's own place to talk, never work. The plan
# never proposes a dispatch for either, whatever its State (an answer on the drive
# issue can move it to Ready), and neither takes one of the round's slots.
standing_issue() {
  printf '%s\n' "$1" | tr ',' '\n' | awk '{ l = tolower($0); gsub(/^[ \t]+|[ \t]+$/, "", l); if (l == "drive" || l == "audit") f = 1 } END { print f ? "yes" : "no" }'
}

# plan_goals_keep ROUND: the plan's goals that are not starts (bringing main in, a fix, a drain, a deploy, a release),
# kept for the approval, since a published round carries starts alone (#5469). The lines number_proposal numbers.
plan_goals_keep() {
  mkdir -p .scratch/drive 2>/dev/null
  printf '%s\n' "$1" | awk 'NF && !/^(dispatch |defer |hold |held |landing |busy |note: |stop:)/' > .scratch/drive/plan-goals.txt 2>/dev/null || true
}

# plan_goals_fresh: the kept goals, when a plan wrote them in the last half hour (PLAN_GOALS_MINUTES).
plan_goals_fresh() {
  [ -n "$(find .scratch/drive/plan-goals.txt -mmin "-${PLAN_GOALS_MINUTES:-30}" 2>/dev/null)" ] || return 0
  tr -d '\r' < .scratch/drive/plan-goals.txt
}

# with_plan_goals APPROVED: APPROVED with the plan's fresh goals it does not already name, ahead of its starts.
with_plan_goals() {
  { printf '%s\n' "$1" | sed 's/^/A/'; plan_goals_fresh | sed 's/^/P/'; } | awk '
    { line = substr($0, 2); if (line == "") next; split(line, f, "\t") }
    /^A/ { have[f[1]] = 1; if (line ~ /^dispatch /) d[++nd] = line; else print line; next }
    !(f[1] in have) { have[f[1]] = 1; print line }
    END { for (i = 1; i <= nd; i++) print d[i] }'
}
