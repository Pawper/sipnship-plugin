#!/bin/sh
# A fix is proposed or approved only for the commit that is the change's head at that moment (specs/010-work, "The
# drive", #5980). A round is planned from an earlier read, and a look cut short can keep an older one, so each fix
# goal is asked of its change again, just before it is proposed and again before it is approved. Sourced by plan.sh and
# approval.sh.

# fix_named_commits LINE: the short commit ids a fix goal names ("red on commit abc1234", "red on commits a, b"), spaced.
fix_named_commits() {
  printf '%s\n' "$1" | sed -n 's/.*red on commits\{0,1\} \([0-9a-f][0-9a-f, ]*\).*/\1/p' | tr ',' ' '
}

# fix_head_why NAMED UNATTENDED HEAD CHECKS STATUS: why a fix goal no longer holds, or nothing when it does. NAMED the
# commits it names; UNATTENDED "yes" for a goal that says the change is red with nobody on it; HEAD the head commit now
# (empty when it could not be read); CHECKS "red", "pending" or "green" for that commit; STATUS its commit status. Pure.
fix_head_why() {
  if [ -z "$3" ]; then  # a goal that says what it saw cannot stand on an older answer; one that says nothing of a commit has nothing to compare
    [ -z "$1" ] && [ "$2" != yes ] || echo "its newest commit could not be read, so no agent is sent on an older answer"; return 0
  fi
  fw_named=yes
  if [ -n "$1" ]; then
    fw_named=no; for fw_c in $1; do case "$3" in "$fw_c"*) fw_named=yes ;; esac; done
  fi
  case "$5" in failure|error) fw_status=red ;; *) fw_status= ;; esac
  if [ "$4" = pending ]; then echo "its newest commit is still waiting on its checks"; return 0; fi
  [ "$4" = green ] && [ "$fw_status" = red ] && return 0  # red from outside its own jobs: the commit status says so
  if [ "$fw_named" = no ]; then echo "it has a newer commit than the one that was red, so its checks are read again first"
  elif [ "$4" = green ] && [ "$2" = yes ]; then echo "its newest commit is no longer red"; fi
}

# drop_moved_fixes LINES HOW: LINES (goal lines) with each "fix-pr N" goal that no longer holds replaced: HOW "busy"
# writes the plan's own "busy N<TAB>TITLE<TAB>why" line, anything else the approval's "held:" line. Two or three REST
# reads a fix goal; every other line passes as it came.
drop_moved_fixes() {
  while IFS= read -r df_line; do
    case "$df_line" in "fix-pr "[0-9]*) ;; *) [ -z "$df_line" ] || printf '%s\n' "$df_line"; continue ;; esac
    df_n=${df_line#fix-pr }; df_n=${df_n%%[!0-9]*}
    df_head=$(gh api "repos/{owner}/{repo}/pulls/$df_n" --jq '.head.sha // ""' 2>/dev/null | tr -d '\r') || df_head=""
    case "$df_head" in *[!0-9a-f]*) df_head="" ;; esac
    df_checks=""; df_status=""
    if [ -n "$df_head" ]; then
      df_checks=$(gh api "repos/{owner}/{repo}/commits/$df_head/check-runs?per_page=100" --jq 'if any(.check_runs[]; .conclusion == "failure" or .conclusion == "timed_out") then "red" elif any(.check_runs[]; .status != "completed") then "pending" else "green" end' 2>/dev/null | tr -d '\r')
      [ "$df_checks" != green ] || df_status=$(gh api "repos/{owner}/{repo}/commits/$df_head/status" --jq .state 2>/dev/null | tr -d '\r')
    fi
    df_unattended=no; case "$df_line" in *"red with nobody on it"*) df_unattended=yes ;; esac
    df_why=$(fix_head_why "$(fix_named_commits "$df_line")" "$df_unattended" "$df_head" "$df_checks" "$df_status")
    if [ -z "$df_why" ]; then printf '%s\n' "$df_line"
    elif [ "$2" = busy ]; then
      df_title=$(printf '%s\n' "$df_line" | cut -s -f2)
      printf 'busy %s\t%s\t%s\n' "$df_n" "$df_title" "$df_why"
    else printf 'held: fix-pr #%s waits: %s\n' "$df_n" "$df_why"; fi
  done <<EOF_DF
$1
EOF_DF
}
