section 'an update says what a project owes to have rounds (7070)'
# Maya's rooftop-garden app has the checks and the queue, and no drive settings, drive issue or connection.
. "$root/scripts/drive/auto-lib.sh"
. "$root/scripts/sync/sync-landing.sh"
. "$root/scripts/sync/sync-rounds.sh"

eq "the drive settings come with an update, as a default of the core files" "1" "$(grep -c '^default .claude/project-drive.json$' "$root/templates/OWNED.txt")"

rr_new() {
  rr_d=$(mktemp -d); rr_bin="$rr_d/bin"; mkdir -p "$rr_bin" "$rr_d/.github/workflows" "$rr_d/.claude"
  : > "$rr_d/.github/workflows/queue-drain.yml"
  [ "${1:-bare}" = ready ] && : > "$rr_d/.claude/project-drive.json"
  # A gh that has a drive issue only when RR_ISSUE is set, is connected only when RR_APP is set, and records an issue made.
  cat > "$rr_bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"labels=drive"*) [ -z "$RR_ISSUE" ] || printf '%s\n' "$RR_ISSUE" ;;
  *"creator=sipnship"*) [ -z "$RR_APP" ] || echo 5 ;;
  "issue create"*) echo "$*" >> "$RR_LOG" ;;
esac
GH
  chmod +x "$rr_bin/gh"
}
rr_run() {  # APPLY ISSUE APP
  ( cd "$rr_d" && PATH="$rr_bin:$PATH" RR_ISSUE="$2" RR_APP="$3" RR_LOG="$rr_d/made.log" SIPNSHIP_CONNECTED='' tpl="$root/templates" apply="$1" only="" willwrite=""
    export RR_ISSUE RR_APP RR_LOG SIPNSHIP_CONNECTED PATH; find_rounds_owed; report_rounds; echo "owed:$rounds_owed" )
}

rr_new bare
rr_out=$(rr_run no "" "")
eq "a project with none of the three names all three, and the order that connecting comes first in words" "1 1 1" "$(printf '%s\n' "$rr_out" | grep -c 'rounds:.*no drive settings') $(printf '%s\n' "$rr_out" | grep -c 'rounds:.*no drive issue') $(printf '%s\n' "$rr_out" | grep -c 'rounds:.*not connected.*Connecting comes first')"
eq "it never offers a timer on the computer" "0" "$(printf '%s\n' "$rr_out" | grep -ci 'scheduled task\|cron')"
eq "a dry run files nothing" "no" "$([ -f "$rr_d/made.log" ] && echo yes || echo no)"
rr_out=$(rr_run yes "" "")
eq "with --apply the drive issue is filed and said" "1 1" "$(printf '%s\n' "$rr_out" | grep -c 'This sync filed one') $(grep -c 'issue create --title Drive --label drive,state:parked' "$rr_d/made.log")"
rm -rf "$rr_d"

rr_new ready
eq "a project with all three owes nothing" "owed:" "$(rr_run no "7	drive,state:parked	0" "app")"
rm -rf "$rr_d"

rr_new bare
rm "$rr_d/.github/workflows/queue-drain.yml"
eq "a project with no queue is told nothing" "owed:" "$(rr_run no "" "")"
rm -rf "$rr_d"

eq "the skill says rounds are switched on from the dashboard and never offers a timer" "1" "$(grep -c 'Never offer to make a scheduled task' "$root/skills/project-drive/SKILL.md")"
