section 'an update reports a queue that cannot land by itself (6890)'
# Maya's rooftop-garden app: a green update must land with no session command, or the sync says what is missing.
. "$root/scripts/sync/sync-landing.sh"

# With the drain and the wake on, a green change starts a drain and lands with no command from a session.
wake="$root/templates/.github/workflows/queue-wake.yml"; drain="$root/templates/.github/workflows/queue-drain.yml"
eq "a finished green run wakes the drain" "1 1" "$(grep -c 'workflow_run:' "$wake") $(grep -c 'queue-drain.yml/dispatches' "$wake" | awk '{print ($1>=1)?1:0}')"
eq "the drain lands with the workflow's own token when the project says so" "1" "$(grep -c 'drain lands with the workflow.s own token' "$drain")"

lp_new() {
  lp_d=$(mktemp -d); lp_bin="$lp_d/bin"; mkdir -p "$lp_bin" "$lp_d/.github/workflows"
  : > "$lp_d/.github/workflows/queue-drain.yml"
  [ "${1:-wake}" = wake ] && : > "$lp_d/.github/workflows/queue-wake.yml"
  # A gh that answers from LP_VAR (a value, or "none" for a missing variable) and LP_SECRETS, and records a variable set.
  cat > "$lp_bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"actions/variables/"*) if [ "$LP_VAR" = none ]; then echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi; echo "$LP_VAR" ;;
  *"actions/secrets"*) printf '%s' "$LP_SECRETS" ;;
  "variable set"*) echo "$*" >> "$LP_LOG" ;;
esac
GH
  chmod +x "$lp_bin/gh"
}
lp_run() { ( cd "$lp_d" && PATH="$lp_bin:$PATH" LP_VAR="$1" LP_SECRETS="$2" LP_LOG="$lp_d/set.log" apply="$3" only="" willwrite="" report_landing ); }

lp_new wake
lp_out=$(lp_run none "" no)
eq "no queue sign-in and no setting: the update says a green change waits for a yes, and what turns it on" "1 1" "$(printf '%s\n' "$lp_out" | grep -c 'landing:.*no sign-in of its own.*waits for a person') $(printf '%s\n' "$lp_out" | grep -c 'QUEUE_LAND_WITH_WORKFLOW_TOKEN --body yes')"
eq "a dry run sets nothing" "no" "$([ -f "$lp_d/set.log" ] && echo yes || echo no)"
lp_out=$(lp_run none "" yes)
eq "with --apply the setting is turned on and said" "1 1" "$(printf '%s\n' "$lp_out" | grep -c 'now lands with the workflow.s own token') $(grep -c 'variable set QUEUE_LAND_WITH_WORKFLOW_TOKEN --body yes' "$lp_d/set.log")"
rm -rf "$lp_d"

lp_new wake
eq "a queue sign-in kept means nothing to say" "" "$(lp_run none 'QUEUE_TOKEN' no)"
eq "landing already on means nothing to say" "" "$(lp_run yes '' no)"
lp_out=$(lp_run no '' yes)
eq "a value the builder set is kept, and said" "1 no" "$(printf '%s\n' "$lp_out" | grep -c 'left as set') $([ -f "$lp_d/set.log" ] && echo yes || echo no)"
rm -rf "$lp_d"

lp_new nowake
lp_out=$(lp_run yes '' no)
eq "a project with no wake workflow is told, in plain words, what it costs" "1" "$(printf '%s\n' "$lp_out" | grep -c 'landing:.*missing the wake workflow.*waits for the next scheduled drain')"
rm -rf "$lp_d"

lp_d=$(mktemp -d); mkdir -p "$lp_d/bin"; cp "$lp_bin/gh" "$lp_d/bin/gh" 2>/dev/null
eq "a project with no queue is told nothing" "" "$(cd "$lp_d" && apply=no only="" willwrite="" report_landing)"
rm -rf "$lp_d"
eq "the update instructions send no session to run the queue" "1" "$(grep -c 'never run `merge-queue.sh` from a session as the normal path' "$root/skills/project-bootstrap/SKILL.md")"

# A project already on the current release still hears about its queue (#7023).
eq "the update reaches the queue check when there is nothing else to update" "1" "$(grep -c 'report_landing; report_rounds; exit 0' "$root/scripts/sync/sync-templates.sh")"
lp_new wake
lp_out=$(lp_run none "" no)
eq "a current project is told once what stops its queue landing" "1" "$(printf '%s\n' "$lp_out" | grep -c 'landing:.*no sign-in of its own')"
lp_out=$(lp_run none "" yes)
eq "a current project run with --apply gets landing turned on" "1" "$(grep -c 'variable set QUEUE_LAND_WITH_WORKFLOW_TOKEN --body yes' "$lp_d/set.log")"
rm -rf "$lp_d"
