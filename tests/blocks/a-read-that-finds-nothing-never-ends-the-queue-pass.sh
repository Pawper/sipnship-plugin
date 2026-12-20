section 'a read that finds nothing never ends the queue pass: a ready issue with no design comment, under set -e (queue)'
# The queue runs under set -e. A bare assignment whose last command is grep ends the whole pass when grep finds
# nothing, and every pass then stopped at "drain round N: reading holds" (#5110). The sample project is Maya's
# rooftop-garden app: ready issue 302 "Water the beds" has a comment that names no design.
nr_dir=$(mktemp -d)
mkdir -p "$nr_dir/bin"
cat > "$nr_dir/bin/gh" <<'NREOF'
#!/bin/sh
[ ! -f "$NR_DIR/down" ] || { echo "HTTP 502" >&2; exit 1; }
case "$*" in
  *"issues?state=open"*) printf '302\n' ;;
  *"issues/302/comments"*) cat "$NR_DIR/comments" 2>/dev/null ;;
  *"pulls/71"*) printf '%s\n' "${NR_STATE:-open}" ;;
esac
exit 0
NREOF
chmod +x "$nr_dir/bin/gh"
# nr_run CODE: CODE under set -e with the queue's held.sh, round.sh and runs.sh loaded; prints what it printed, then rc=.
nr_run() {
  NR_DIR=$nr_dir PATH="$nr_dir/bin:$PATH" sh -c 'set -e; q=$1; . "$q/held.sh"; . "$q/round.sh"; . "$q/runs.sh"
    queue_note_post() { printf "%s|%s\n" "$1" "$2" >> "$NR_DIR/notes"; }
    eval "$2"; echo "rc=$?"' sh "$root/templates/scripts/ci/queue" "$1" 2>&1
}
: > "$nr_dir/notes"
printf 'Please start on the watering schedule first.\n' > "$nr_dir/comments"
eq "a ready issue whose comments name no design does not end the pass" "rc=0" "$(nr_run 'free_design_builds')"
: > "$nr_dir/comments"
eq "a ready issue with an empty comment read does not end the pass" "rc=0" "$(nr_run 'free_design_builds')"
printf 'Held because this build waits on the read of its design (pull request #71). It starts once the design is approved.\n' > "$nr_dir/comments"
eq "a design that cannot be read leaves the build as it was and the pass goes on" "rc=0" "$(NR_STATE='' nr_run 'free_design_builds')"
touch "$nr_dir/down"
eq "a failed read of the issues does not end the pass" "rc=0" "$(nr_run 'free_design_builds')"
eq "a failed read does not end hold_designs either" "rc=0" "$(nr_run 'hold_designs')"
rm -f "$nr_dir/down"
NR_STATE=merged nr_run 'free_design_builds' > /dev/null
eq "a design that landed still frees its build, once" "1" "$(grep -c '^302|No longer held: its design (pull request #71) has landed' "$nr_dir/notes")"
eq "a marker with no units in it reads as nothing, not as a failure" "rc=0" "$(nr_run 'round_parse "sipnship-proposal {\"held\":[]}"')"
# The shape itself: no assignment in the queue's scripts ends in a bare grep, which exits 1 on no match.
eq "no assignment in the queue's scripts ends in a grep with nothing after it" "0" "$(grep -hE '^[[:space:]]*[a-zA-Z_0-9]+=\$\((.*\| *)?grep [^|)]*\)[[:space:]]*(#.*)?$' "$root"/templates/scripts/ci/queue/*.sh | grep -vcE '\|\| |grep -c' || true)"
rm -rf "$nr_dir"
