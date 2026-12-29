section 'a paused change says its waiting checks are paused (queue)'
# Maya's rooftop-garden app: change 48 (watering page). Its quick checks ran, "beds" is on a machine, "frost" was never
# sent and the line's own "CI passed" waits. A stand-in for GitHub keeps the words.
pw=$(mktemp -d); mkdir -p "$pw/bin" "$pw/q"
cat > "$pw/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"pulls/48"*) printf 'open\tabc123\t%s\n' "$(cat "$PW_DIR/labels")" ;;
  *"commits/abc123/status"*) cat "$PW_DIR/states" ;;
  *"statuses/abc123"*)
    [ -z "${PW_REFUSE:-}" ] || exit 1
    c=""; d=""; for a in "$@"; do case "$a" in context=*) c=${a#context=} ;; description=*) d=${a#description=} ;; esac; done
    printf '%s=%s\n' "$c" "$d" >> "$PW_DIR/wrote"
    awk -F'\t' -v OFS='\t' -v c="$c" -v d="$d" '$1 == c { $4 = d } { print }' "$PW_DIR/states" > "$PW_DIR/new" && mv "$PW_DIR/new" "$PW_DIR/states" ;;
esac
exit 0
GH
chmod +x "$pw/bin/gh"
cat > "$pw/run.sh" <<PWS
#!/bin/sh
here="$root/templates/scripts/ci"
set -e
. "\$here/queue/pause.sh"
flaky_dir="\$PW_DIR/q"
say() { printf '%s\n' "\$*" >> "\$PW_DIR/log"; }
gh_write() { gh "\$@"; }
for pw_step in "\$@"; do
  case "\$pw_step" in
    words) pause_words 48 ;;
    look-paused) echo 48 > "\$flaky_dir/paused.now"; pause_words_look; pause_words_look ;;
    look-none) : > "\$flaky_dir/paused.now"; pause_words_look ;;
  esac
done
echo alive >> "\$PW_DIR/log"
PWS
pw_run() { : > "$pw/wrote"; : > "$pw/log"; ( PATH="$pw/bin:$PATH"; PW_DIR="$pw"; export PATH PW_DIR; sh "$pw/run.sh" "$@" ) >/dev/null 2>&1; }
pw_fresh() {
  rm -f "$pw/q/pause.words"
  printf 'CI part: beds\tpending\thttps://example.test/runs/1\tWaiting for a machine in line\nCI part: frost\tpending\t\tWaiting for a machine in line\nCI passed\tpending\t\tWaiting for SipNShip'"'"'s line to check this change\n' > "$pw/states"
}
paused_part="CI part: frost=Waiting because this change is paused; resume it and what is unsent is sent"
paused_sum="CI passed=Waiting for SipNShip's line, which sends nothing while this change is paused"

pw_fresh; echo 'queue:paused' > "$pw/labels"
pw_run words
eq "the unsent part and the line's wait say paused; a part already sent keeps its words" "$paused_part|$paused_sum" "$(paste -sd'|' "$pw/wrote")"
pw_run words
eq "said once, not again" "0" "$(grep -c . "$pw/wrote" || true)"
echo ready > "$pw/labels"
pw_run words
eq "resumed, they wait for a machine and the line again" "CI part: frost=Waiting for a machine in line|CI passed=Waiting for SipNShip's line to check this change" "$(paste -sd'|' "$pw/wrote")"

# A change opened paused or labelled by hand asks no request: the drain's round puts the words right, and back.
pw_fresh; echo 'queue:paused' > "$pw/labels"
pw_run look-paused
eq "a round that reads it paused says so, once for the same paused set" "2" "$(grep -c . "$pw/wrote" || true)"
echo ready > "$pw/labels"
pw_run look-none
eq "a label taken off by hand is put right by the next round" "2 0" "$(grep -c . "$pw/wrote" || true) $(grep -c . "$pw/q/pause.words" || true)"

pw_fresh; echo 'queue:paused' > "$pw/labels"
PW_REFUSE=1; export PW_REFUSE
pw_run words
unset PW_REFUSE
eq "a refused write is said and stops nothing" "1 1" "$(grep -c 'could not be renamed' "$pw/log" || true) $(grep -c '^alive' "$pw/log" || true)"

# The quick checks' run of a change already paused announces its other parts as paused.
cat > "$pw/announce.sh" <<PWS
. "$root/templates/scripts/ci/dispatched-part.sh"
part_announce abc123 "checks frost"
PWS
announce() { : > "$pw/wrote"; printf 'checks\n' > "$pw/states"; ( PATH="$pw/bin:$PATH"; PW_DIR="$pw"; JOB_LABELS="$1"; export PATH PW_DIR JOB_LABELS; sh "$pw/announce.sh" ) >/dev/null 2>&1; }
announce 'ready,queue:paused'
eq "announced on a paused change, a part says it is paused" "$paused_part" "$(cat "$pw/wrote")"
announce 'ready'
eq "announced otherwise, a part waits for a machine" "CI part: frost=Waiting for a machine in line" "$(cat "$pw/wrote")"

# The words stay ones the line, the drain and the sign-off read as a wait, never as running.
eq "the paused wait is still read as the line's" "1" "$(printf '%s' "${paused_sum#*=}" | grep -c "^Waiting for SipNShip's line" || true)"
rm -r "$pw" 2>/dev/null || :
