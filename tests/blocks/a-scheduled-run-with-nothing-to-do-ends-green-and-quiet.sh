section 'a scheduled run with nothing to do ends green and quiet'
qd_wf="$root/templates/.github/workflows/queue-drain.yml"
au_wf="$root/templates/.github/workflows/audit.yml"
# The drain's recent-drain check reads the last finish with a date that may not parse: that is no reason to fail.
eq "the drain reads a last finish it cannot parse as none, never as a failure" "1 1" "$(grep -c 'last_s=$(date -u -d "$last" +%s 2>/dev/null || true)' "$qd_wf") $(grep -c 'case "$GAP" in' "$qd_wf")"
quiet_dir="$(mktemp -d)"
# The same lines, run with errexit on an unreadable time and an unreadable gap.
cat > "$quiet_dir/skip.sh" <<'FX'
set -eo pipefail
last="not a time"; GAP="x"; RUN_KIND=schedule
last_s=""; [ -z "$last" ] || last_s=$(date -u -d "$last" +%s 2>/dev/null || true)
case "$last_s" in ''|*[!0-9]*) last_s="" ;; esac
case "$GAP" in ''|*[!0-9]*) GAP=10 ;; esac
if [ -n "$last_s" ] && [ "$RUN_KIND" = schedule ]; then age=$(( $(date -u +%s) - last_s )); echo skipped; fi
echo done
FX
eq "an unreadable time ends the step green with no skip" "done" "$(bash "$quiet_dir/skip.sh" 2>&1)"
rm -rf "$quiet_dir"
# The audit: an older copy of the scripts with no nightly audit ends green; a failure already said is not said again.
eq "the audit ends green when its script is not in the project's copy yet" "1 1" "$(grep -c 'if \[ ! -f scripts/ci/nightly-audit.sh \]' "$au_wf") $(grep -c 'is already said on' "$au_wf")"
