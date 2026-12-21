section 'a failed release does not hold back its own repair (4629)'
# The queue holds a change whose issue waits on the owner, so a failed release that opened waiting on the owner held
# back the very change that repaired it. Only a refused key is the owner's to fix; every other failure opens Ready, for
# the agent that takes it. Maya's rooftop-garden app is the sample.
rr_script="$root/../scripts/release-red.sh"; rr_lib="$root/../scripts/ci/waiting-hold-lib.sh"; rr_held="$root/../scripts/ci/queue/held.sh"
if [ -f "$rr_script" ] && [ -f "$rr_lib" ] && [ -f "$rr_held" ]; then
rr_dir=$(mktemp -d); mkdir -p "$rr_dir/bin" "$rr_dir/tmp"
cat > "$rr_dir/bin/gh" <<'STUB'
#!/bin/sh
echo "CALL $*" >> "$GH_LOG"
bodyfile=""
for a in "$@"; do case "$a" in body=@*) bodyfile="${a#body=@}"; { echo "BODY:"; cat "${a#body=@}"; echo "END"; } >> "$GH_LOG" ;; esac; done
case "$*" in
  *"-X POST repos/{owner}/{repo}/issues/"*"/comments"*) [ -z "${GH_FAIL_STEPS:-}" ] || [ "$(head -n 1 "$bodyfile")" != "Instructions:" ] || exit 1 ;;
  *"issues?labels=release-red"*) printf '%s\n' "$GH_OPEN" ;;
  *"-X POST repos/{owner}/{repo}/issues -f title"*) echo 77 ;;
esac
exit 0
STUB
chmod +x "$rr_dir/bin/gh"
# rr_run OPEN WHY: the release-red script as the release workflow runs it, with the open issue as given (empty: none).
. "$root/templates/scripts/ci/self-issue-lib.sh"
rr_run() {
  : > "$rr_dir/log"
  ( PATH="$rr_dir/bin:$PATH" GH_LOG="$rr_dir/log" GH_OPEN="$1" GH_FAIL_STEPS="${3:-}" RUNNER_TEMP="$rr_dir/tmp" RELEASE_RED_SOURCE_ONLY=yes
    export PATH GH_LOG GH_OPEN GH_FAIL_STEPS RUNNER_TEMP
    set -- plugin-v0.43.275 https://example.test/run/9 "$2"; . "$rr_script"; release_red_main ) > "$rr_dir/out" 2>&1
  cat "$rr_dir/log"
}
rr_a=$(rr_run "" "")
eq "a failure that is not a refused key opens Ready, never waiting on the owner" "yes 0" "$(printf '%s\n' "$rr_a" | grep -q 'labels\[\]=state:ready' && echo yes) $(printf '%s\n' "$rr_a" | grep -c 'labels\[\]=state:waiting-on-owner')"
eq "and its comment is for the agent that takes it, not Instructions" "yes 0" "$(printf '%s\n' "$rr_a" | grep -q 'For the agent that takes this' && echo yes) $(printf '%s\n' "$rr_a" | grep -c '^Instructions:')"
eq "and never tells anyone to run the release by hand as the way out" "yes yes" "$(printf '%s\n' "$rr_a" | grep -q 'Do not run the Plugin release workflow by hand' && echo yes) $(printf '%s\n' "$rr_a" | grep -q 'a repair and then a new version' && echo yes)"
rr_b=$(rr_run "" refused)
eq "a refused key opens waiting on the owner, with the Instructions comment" "yes yes 0" "$(printf '%s\n' "$rr_b" | grep -q 'labels\[\]=state:waiting-on-owner' && echo yes) $(printf '%s\n' "$rr_b" | grep -q '^Instructions:' && echo yes) $(printf '%s\n' "$rr_b" | grep -c 'labels\[\]=state:ready')"
eq "and its steps never say to run the release by hand" "0" "$(printf '%s\n' "$rr_b" | grep -c 'run the Plugin release workflow once')"
# An issue already open as Ready, when a later failure is a refused key, moves to waiting on the owner, steps first.
rr_c=$(rr_run "88	2026-12-16T01:00:00Z	0	state:ready" refused)
eq "a later refused key on a Ready issue leaves the steps, then waits on the owner" "yes yes yes" "$(printf '%s\n' "$rr_c" | grep -q '^Instructions:' && echo yes) $(printf '%s\n' "$rr_c" | grep -q 'POST repos/{owner}/{repo}/issues/88/labels -f labels\[\]=state:waiting-on-owner' && echo yes) $(printf '%s\n' "$rr_c" | grep -q 'DELETE repos/{owner}/{repo}/issues/88/labels/state:ready' && echo yes)"
eq "the steps are a comment of their own, whose first word is Instructions:, after the again comment" "yes yes" "$(printf '%s\n' "$rr_c" | grep -A1 '^BODY:' | grep -q '^Instructions:' && echo yes) $([ "$(printf '%s\n' "$rr_c" | grep -A1 '^BODY:' | grep -v '^BODY:\|^--' | head -n 1 | cut -c1-5)" = Again ] && echo yes)"
eq "the steps come before the state is set" "yes" "$([ "$(printf '%s\n' "$rr_c" | grep -n '^Instructions:' | head -1 | cut -d: -f1)" -lt "$(printf '%s\n' "$rr_c" | grep -n 'labels/state:ready\|issues/88/labels ' | head -1 | cut -d: -f1)" ] && echo yes)"
# An issue an agent has taken (In progress, either spelling) ends with one State label, and one failed steps comment keeps the wait unset.
rr_g=$(rr_run "88	2026-12-16T01:00:00Z	0	state: in-progress" refused)
eq "a later refused key takes the other State label off, in either spelling" "yes yes" "$(printf '%s\n' "$rr_g" | grep -q 'DELETE repos/{owner}/{repo}/issues/88/labels/state:%20in-progress' && echo yes) $(printf '%s\n' "$rr_g" | grep -q 'issues/88/labels -f labels\[\]=state:waiting-on-owner' && echo yes)"
rr_h=$(rr_run "88	2026-12-16T01:00:00Z	0	state:ready" refused yes)
eq "when the steps could not be posted the wait is not set, and nothing is taken off" "0" "$(printf '%s\n' "$rr_h" | grep -c '/labels')"
# A later failure that is not the key leaves an issue waiting on the owner alone, and says it was not the key.
rr_d=$(rr_run "88	2026-12-16T01:00:00Z	1	" "")
eq "a later failure that is not the key leaves a wait alone, saying it was not the key" "yes 0" "$(printf '%s\n' "$rr_d" | grep -q 'not the key' && echo yes) $(printf '%s\n' "$rr_d" | grep -c '/labels')"
rr_e=$(rr_run "88	2026-12-16T01:00:00Z	0	state:ready" "")
eq "a later failure on a Ready issue only comments" "0 yes" "$(printf '%s\n' "$rr_e" | grep -c '/labels') $(printf '%s\n' "$rr_e" | grep -q 'Again, since' && echo yes)"
# The queue's log names the reason for a change held through its issue.
rr_f=$( ( . "$rr_lib"; held_names "4622 4630" "$(printf '4622\t4620\n')" ) )
eq "the queue's log names the issue a held change waits on" " #4622 (its issue #4620 waits on the owner) #4630" "$rr_f"
eq "and the round uses it" "yes" "$(grep -q 'held_names "$dh_held"' "$rr_held" && echo yes)"
rm -rf "$rr_dir"
fi
