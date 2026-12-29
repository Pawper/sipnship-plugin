#!/bin/sh
# Leaves one comment on the drive issue saying the plugin wake on this
# computer heard a press and did not take the start, and why (#3013, #3017),
# so wake-report.sh can count those cases beside the starts. The comment's
# words and marker are wake-passed-lib.sh's wake_passed_comment; this script only
# finds the open issue labeled drive and posts it, over REST. A post that
# fails says so on stderr and exits 1: the pass itself is already done, so the
# wake goes on whatever happens here. The comment goes through log_post
# (log-post-lib.sh): as SipNShip where connected, else with the builder's gh.
#
# Usage, from the project root:
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/wake-passed.sh" WHY [MACHINE]
# WHY is one of the reasons wake_passed_comment (wake-passed-lib.sh) names; MACHINE the
# connected computer's own name. SIPNSHIP_WAKE_KIND says which kind heard it.
here=$(dirname "$0")
. "$here/wake-passed-lib.sh"
. "$here/app-post-lib.sh"
. "$here/log-post-lib.sh"

why=${1:-}
[ -n "$why" ] || { echo "wake-passed: say why the start was not taken" >&2; exit 2; }
issue=$(gh api "repos/{owner}/{repo}/issues?labels=drive&state=open&per_page=1" --jq '.[0].number // empty' 2>/dev/null) || { . "$here/gh-limit-lib.sh"; echo "wake-passed: $(drive_lookup_why), so the pass was not recorded." >&2; exit 1; }
issue=$(printf '%s' "$issue" | tr -d '\r' | cut -f1)
[ -n "$issue" ] || { echo "wake-passed: no open issue is labeled drive, so the pass was not recorded." >&2; exit 1; }
body_file="${TMPDIR:-/tmp}/wake-passed.$$.md"
wake_passed_comment "${SIPNSHIP_WAKE_KIND:-wake}" "$why" "${2:-}" > "$body_file"
# A pass that would say what a note from this computer already said is not posted again that day (#5668):
# it is counted instead, and the next such note carries the count (#6763). One line a note in the file:
# the note, when it was posted, and how many like it have not been posted.
last=.scratch/drive/wake-passed-last.txt
said="$issue $(cksum < "$body_file" | cut -d' ' -f1)"; now=$(date +%s); at=0; more=0
if [ -f "$last" ]; then
  was=$(S="$said" awk -F'\t' '$1 == ENVIRON["S"] { print $2 " " $3 + 0 }' "$last" | tail -n 1)
  at=${was%% *}; more=${was#* }
  case "$at" in ''|*[!0-9]*) at=0 ;; esac
  case "$more" in ''|*[!0-9]*) more=0 ;; esac
fi
# keep AT MORE: this note's line, written over its old one.
keep() {
  mkdir -p .scratch/drive 2>/dev/null || return 0
  { [ ! -f "$last" ] || S="$said" awk -F'\t' '$1 != ENVIRON["S"]' "$last"; printf '%s\t%s\t%s\n' "$said" "$1" "$2"; } > "$last.new" && mv "$last.new" "$last"
}
if [ $((now - at)) -lt 86400 ]; then
  keep "$at" $((more + 1)); rm -f "$body_file"
  echo "The last note on #$issue already says this ($why), so nothing was posted again; it is counted for the next one."; exit 0
fi
[ "$more" -eq 0 ] || wake_passed_comment "${SIPNSHIP_WAKE_KIND:-wake}" "$why" "${2:-}" "$more" > "$body_file"
# Posted as SipNShip where the project is connected, as every other line on the drive issue is (#5234).
if ! log_post drive "$issue" "$body_file" >/dev/null 2>"$body_file.err"; then
  rm -f "$body_file" "$body_file.err"
  echo "wake-passed: GitHub refused the comment on #$issue, so the pass was not recorded." >&2
  exit 1
fi
# The one line a refused call leaves: the pass went out under the builder's own sign-in instead.
[ ! -s "$body_file.err" ] || head -n 1 "$body_file.err" >&2
rm -f "$body_file" "$body_file.err"
keep "$now" 0
echo "Recorded on #$issue: the plugin wake did not take this start ($why)."
