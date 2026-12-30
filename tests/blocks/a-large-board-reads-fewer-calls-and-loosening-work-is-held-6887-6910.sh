section 'a large board reads fewer calls, and work that loosens what an agent may do is held (6887, 6910)'
. "$root/scripts/drive/plan-holds-lib.sh"
. "$root/scripts/drive/pr-read-lib.sh"
lb_tab=$(printf '\t')
# Maya's rooftop-garden app: thirty red changes, each on a branch of its own. The failed runs are read once for all of
# them, not once a change, and every change gets the same rows it got from its own read.
lb_dir=$(mktemp -d); : > "$lb_dir/calls"
gh() {
  printf '%s\n' "$*" >> "$lb_dir/calls"
  case "$*" in
    *"branch="*) printf 'run-alone\tsha-alone\t1700000000\n' ;;
    *) i=1; while [ "$i" -le 30 ]; do printf '%s\tsha%s\t170000%s\tbeds-%s\n' "$((9000 + i))" "$i" "$i" "$i"; i=$((i + 1)); done ;;
  esac
}
lb_all=""; pfr_bulk_read=""; lb_i=1
while [ "$lb_i" -le 30 ]; do pr_failed_runs "beds-$lb_i"; lb_all="$lb_all$pfr_rows;"; lb_i=$((lb_i + 1)); done
eq "thirty red changes read the failed runs in one call" "1" "$(grep -c . "$lb_dir/calls")"
eq "each change gets its own run, and only its own" "9007${lb_tab}sha7${lb_tab}1700007" "$(pr_failed_runs beds-7; printf '%s' "$pfr_rows")"
eq "a change with no failed run among a whole read has none, and costs no call" "1 " "$(grep -c . "$lb_dir/calls") $(pr_failed_runs beds-99; printf '%s' "$pfr_rows")"
# A read that came back full may have left a branch out: that change is asked alone, as before.
lb_full() { i=1; while [ "$i" -le 100 ]; do printf '%s\tsha%s\t1700%s\tother-%s\n' "$i" "$i" "$i" "$i"; i=$((i + 1)); done; }
gh() { case "$*" in *"branch=beds-1&"*) printf 'run-alone\tsha-alone\t1700000000\n' ;; *) lb_full ;; esac; }
pfr_bulk_read=""; pr_failed_runs beds-1
eq "a full read is not trusted: the change is asked alone" "run-alone${lb_tab}sha-alone${lb_tab}1700000000" "$pfr_rows"
eq "the pull request step uses the one read" "1 0" "$(grep -c 'pr_failed_runs "\$p_ref"' "$root/scripts/drive/pr-read-lib.sh") $(grep -c 'p_runs=\$(gh api' "$root/scripts/drive/pr-read-lib.sh")"
rm -rf "$lb_dir"; unset -f gh

# Work that loosens what an unattended agent may do is never approved for one, Auto Drive on or off.
lb_facts=$(printf 'issue\t301\tLet unattended agents run any command in the garden app\tstate: ready\tno\tWiden the allowlist so a background agent can run anything.\nissue\t302\tLoosen the permissions of agent runs\tstate: ready\tno\tx\nissue\t303\tWater the rooftop beds on a timer\tstate: ready\tno\tThe beds get water at dawn.\nissue\t304\tWiden the permissions for agent runs\tstate: in-progress\tno\tx\n')
eq "a ready issue that loosens agent permissions is held for a session the builder is in; ordinary work and work already begun are not" "hold${lb_tab}301${lb_tab}Let unattended agents run any command in the garden app${lb_tab}Loosens what an agent may do on its own, so it waits for a session you are in
hold${lb_tab}302${lb_tab}Loosen the permissions of agent runs${lb_tab}Loosens what an agent may do on its own, so it waits for a session you are in" "$(loosening_ready_holds "$lb_facts")"
eq "the plan reads those holds with its other reasons" "1" "$(grep -c 'loosening_ready_holds' "$root/scripts/drive/plan-reasons-lib.sh")"
eq "the skill says such work waits for a session the builder is in" "1" "$(grep -c 'loosens what an unattended agent may do' "$root/skills/project-drive/SKILL.md")"
