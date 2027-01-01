section 'a slow look still reads what a start cannot be made without (#7215)'
sr_dir=$(mktemp -d)
cat > "$sr_dir/gh" <<'EOF_SR'
#!/bin/sh
case "$*" in *issues/comments*|*search/*) ;; *issues/41/comments*) printf '2026-12-31T20:00:00Z\tmaya\tWater the tomatoes\n' ;; *) printf '41\t1\n' ;; esac
EOF_SR
chmod +x "$sr_dir/gh"
sr_run() ( # a plan 140 seconds into its 150: past its late mark, as on a busy board
  PATH="$sr_dir:$PATH"; export SIPNSHIP_HOME="$sr_dir/home"
  . "$root/scripts/drive/plan-bound-lib.sh"; . "$root/scripts/drive/issue-reads-lib.sh"; . "$root/scripts/drive/look-cache-lib.sh"
  . "$root/scripts/drive/round-lib.sh"; . "$root/scripts/drive/comment-lib.sh"; . "$root/scripts/drive/auto-lib.sh"; . "$root/scripts/drive/plan-read-lib.sh"; . "$root/scripts/drive/taken-lib.sh"
  timeout() { echo "$1" >> "$sr_dir/caps"; shift; "$@"; }
  PLAN_SECONDS=150; SECONDS=140; ir_dir=$sr_dir; ir_late_at=$(plan_late_at)
  "$@"
)
sr_plain() { gh api 'repos/{owner}/{repo}/issues?state=open' >/dev/null && echo made || echo refused; }
eq "an ordinary read past the late mark is not made" "refused" "$(sr_run sr_plain)"
: > "$sr_dir/caps"
eq "the drive issue is found past it" "41	1" "$(sr_run drive_issue_line)"
eq "its notes are read past it, with no word that they were not" "2026-12-31T20:00:00Z	maya	Water the tomatoes" "$(sr_run read_drive_comments '41	x	1')"
eq "the Taken by notes are read past it, so nothing is held unread" "" "$(sr_run taken_ready_holds 'issue	42	Sprinklers	state:ready')"
eq "each of those reads had its ordinary time, never the five seconds of a plan at its limit" "0" "$(grep -cx '[0-9]' "$sr_dir/caps")"
