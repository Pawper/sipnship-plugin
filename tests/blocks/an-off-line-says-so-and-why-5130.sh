section 'an off line says so and why in the queue log, a batch check line and the audit'
# The words SipNShip keeps for an off line (queue/line-off.sh), read with a fake curl for the service and a fake gh for
# GitHub; Maya's rooftop-garden app. Everything runs in a child shell, so no name is left behind for later blocks.
lo_dir=$(mktemp -d "$root/../.scratch/lo.XXXXXX")
mkdir -p "$lo_dir/bin"
cat > "$lo_dir/bin/curl" <<'LOCEOF'
#!/bin/sh
cat > /dev/null
printf '%s\n' "$*" >> "$LO_DIR/calls"
[ ! -f "$LO_DIR/down" ] || exit 22
cat "$LO_DIR/answer"
LOCEOF
cat > "$lo_dir/bin/gh" <<'LOGEOF'
#!/bin/sh
case "$*" in *"pulls/41"*) cat "$LO_DIR/branch" ;; esac
LOGEOF
chmod +x "$lo_dir/bin/curl" "$lo_dir/bin/gh"
printf 'say\tThe line is off since 11:56 PM. Why: a change waited an hour in the line.\n' > "$lo_dir/answer"
# lo_run CODE [NAME=VALUE...]: CODE with line-off.sh loaded and a sign-in set; the queue's say prints "log: ...".
lo_run() (
  lo_code=$1; shift
  cd "$lo_dir" || exit 1
  export PATH="$lo_dir/bin:$PATH" LO_DIR="$lo_dir" SIPNSHIP_REPO_TOKEN=machine SIPNSHIP_REPO_ID=4242
  for kv in "$@"; do export "$kv"; done
  here="$root/templates/scripts/ci"
  say() { printf 'log: %s\n' "$*"; }
  . "$here/queue/line-off.sh"
  eval "$lo_code"
)
lo_words='The line is off since 11:56 PM. Why: a change waited an hour in the line.'
: > "$lo_dir/calls"
eq "the queue's log says an off line and why" "log: $lo_words" "$(lo_run line_off_say)"
eq "it asks the service for this project's own line" "1" "$(grep -c 'sipnship.dev/v1/repos/4242/queue/line' "$lo_dir/calls")"
eq "a second pass says it again" "log: $lo_words
log: $lo_words" "$(lo_run 'line_off_say; line_off_say')"
echo batch-2026-12-20 > "$lo_dir/branch"
eq "a batch's checks line says it" "$lo_words" "$(lo_run 'line_off_batch_say "$here" 41')"
echo maya/rain-gauge > "$lo_dir/branch"
eq "a change that is not a batch says nothing of it" "" "$(lo_run 'line_off_batch_say "$here" 41')"
eq "the audit is quiet while the rest is still running" "" "$(lo_run 'sh "$here/line-audit.sh"' CI_LINE=off)"
printf 'say\t%s\noverdue\t%s It has been off longer than its rest.\n' "$lo_words" "$lo_words" > "$lo_dir/answer"
eq "the audit says when it has been off longer than its rest" "$lo_words It has been off longer than its rest." "$(lo_run 'sh -e "$here/line-audit.sh"' CI_LINE=off)"
: > "$lo_dir/calls"
eq "a project that never had the line asks nothing" "|0" "$(lo_run 'sh "$here/line-audit.sh"' CI_LINE=)|$(grep -c . "$lo_dir/calls")"
touch "$lo_dir/down"
eq "a service that cannot be read says nothing and stops nothing" "0|" "$(lo_run 'set -e; line_off_say; echo "0|"')"
rm -f "$lo_dir/down"; : > "$lo_dir/answer"
eq "a line that is on says nothing" "" "$(lo_run line_off_say)"
printf 'off\tSat, Dec 19, 9:00 AM: a change waited an hour.\noff\tSat, Dec 19, 2:00 PM: GitHub did not answer.\n' > "$lo_dir/answer"
eq "the offs on record say nothing in the queue's log" "" "$(lo_run line_off_say)"
eq "run by itself it prints each off on record" "Sat, Dec 19, 9:00 AM: a change waited an hour.
Sat, Dec 19, 2:00 PM: GitHub did not answer." "$(lo_run 'sh "$here/queue/line-off.sh"')"
eq "the queue reads it at every tick, and pr-checks under its line" "1 1 1" "$(grep -cF '|| . "$here/queue/line-off.sh"' "$root/templates/scripts/ci/queue/requests.sh") $(grep -c '|| line_off_say; rt_at' "$root/templates/scripts/ci/queue/requests.sh") $(grep -c 'line_off_batch_say "$here/ci" "$pr"' "$root/templates/scripts/pr-checks.sh")"
eq "the plugin ships the words" "1" "$(grep -cx 'scripts/ci/queue/line-off.sh' "$root/templates/OWNED.txt")"
rm -rf "$lo_dir"
