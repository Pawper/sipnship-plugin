section 'the drain reads with its own token and merges with the queue token'
qd_live=$(sed '/^  rehearse:/,$d' "$root/templates/.github/workflows/queue-drain.yml" | grep -v '^ *#')
qt_mq="$mq_all"
eq "the workflow may read checks, and write statuses for a paused change's words" "1 1" "$(printf '%s\n' "$qd_live" | grep -c '^  checks: read$') $(printf '%s\n' "$qd_live" | grep -c '^  statuses: write ')"
eq "the drain steps (and the ask whether one is owed, the kept machines following the need, the line saying which rules the run uses, the runner line's lease, the wake of the drive, the look for a newer release, and the faster place's try) read with the workflow's token and pass the queue token apart" "9 3" "$(printf '%s\n' "$qd_live" | grep -c '^          GH_TOKEN: \${{ github.token }}$') $(printf '%s\n' "$qd_live" | grep -c '^          QUEUE_MERGE_TOKEN: \${{ steps.app.outputs.token }}$')"
eq "with no queue token the drain no longer stops; it lands with its own token" "0 2" "$(printf '%s\n' "$qd_live" | grep -c 'if \[ -z "\$QUEUE_MERGE_TOKEN" \]') $(printf '%s\n' "$qd_live" | grep -c "QUEUE_OWN_TOKEN:")"
eq "the drain signs in as the queue App, then QUEUE_TOKEN, and asks for an identity token" "1 1 1" "$(printf '%s\n' "$qd_live" | grep -c 'queue-app-token.sh') $(printf '%s\n' "$qd_live" | grep -c '\[ -n "\$t" \] || t=\$QUEUE_TOKEN') $(printf '%s\n' "$qd_live" | grep -c '^  id-token: write$')"
qt_dir=".scratch/qt-stub.$$"
mkdir -p "$qt_dir"
printf '#!/bin/sh\necho "$GH_TOKEN" >> "$QT_LOG"\n' > "$qt_dir/gh"
chmod +x "$qt_dir/gh"
eval "$(grep '^gh_write()' "$qt_mq")"
export QT_LOG="$qt_dir/log"
: > "$QT_LOG"
( PATH="$qt_dir:$PATH"; GH_TOKEN=read-token; unset QUEUE_MERGE_TOKEN; gh_write api x )
( PATH="$qt_dir:$PATH"; GH_TOKEN=read-token; QUEUE_MERGE_TOKEN=merge-token; gh_write api x )
eq "gh_write uses GH_TOKEN alone, then the queue token when set" "read-token merge-token" "$(tr '\n' ' ' < "$QT_LOG" | sed 's/ $//')"
rm -f "$qt_dir/gh" "$QT_LOG"
rmdir "$qt_dir" 2>/dev/null || true
eq "no change to GitHub bypasses gh_write" "0" "$(grep -v '^[[:space:]]*#' "$qt_mq" | grep -c 'gh api -X \(POST\|PUT\|PATCH\|DELETE\)\|gh run \(rerun\|cancel\)')"
eq "the rush folder is made before the list is read" "yes" "$(grep -B1 'rush_now=\$(rush_landable' "$qt_mq" | grep -q 'mkdir -p "\$flaky_dir"' && echo yes || echo no)"
eq "the queue note names the checks limit and the workflows permission" "1 1" "$(grep -c 'no such permission' "$root/templates/scripts/ci/QUEUE.md") $(grep -c 'Workflows read and write' "$root/templates/scripts/ci/QUEUE.md")"

