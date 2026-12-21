# The fake GitHub the line's queue steps meet, shared by the blocks that test
# scripts/ci/queue/line-lease.sh and scripts/ci/queue/line-batch.sh. Sourced
# by a block; ll_setup makes a fresh folder for it.
#
# Variables: one file each under vars/, missing is a 404. LL_WRITE_FAIL=1
# refuses every variable write; LL_VARS_TOKEN, when set, is the one sign-in
# that may read or write them. LL_RENEW=1 has SipNShip renew its hold (the
# lease, then the switch on) while the open changes are read. LL_RUNS_FAIL=SHA
# refuses the read of that head's newest run. Open changes come from gh/pulls
# (NUMBER<TAB>SHA), each head's newest run from gh/run-SHA
# (ID<TAB>STATUS<TAB>ATTEMPT) and its jobs from gh/jobs-ID; how many "CI
# passed" statuses a head carries from gh/status-SHA (none when missing), and
# their states, newest first, from gh/states-SHA (STATE<TAB>DESCRIPTION).
# "gh run view ID" answers from gh/view-ID: the run's event, then its jobs. A
# dispatch of a change's checks is logged as "dispatch PR SHA", a read of a
# head's states as "statuses SHA", a read of a run as "view ID".

# ll_setup: a fresh folder in ll_dir with the fake gh in its bin/, and Maya's
# rooftop-garden app: three open changes. "Water schedule reminders" (41) had
# its checks skipped by the switch; "Seed swap board" (42) was run again
# already, and that run read the switch as it was and skipped them again;
# "Shade cloth sizes" (43) ran its checks.
ll_setup() {
  ll_dir=$(mktemp -d "$root/../.scratch/ll.XXXXXX")
  mkdir -p "$ll_dir/bin" "$ll_dir/vars" "$ll_dir/gh"
  cat > "$ll_dir/bin/gh" <<'LLGHEOF'
#!/bin/sh
args="$*"
method=GET
case "$args" in *"-X PATCH"*) method=PATCH ;; *"-X POST"*) method=POST ;; esac
name=""; value=""
for a in "$@"; do case "$a" in name=*) name=${a#name=} ;; value=*) value=${a#value=} ;; esac; done
# LL_BLIND=TOKEN[,TOKEN]: sign-ins that cannot see the project; GitHub answers them "not found" to everything.
case ",${LL_BLIND:-}," in *",$GH_TOKEN,"*) echo "HTTP 404: Not Found" >&2; exit 1 ;; esac
case "$method $args" in
  *actions/variables*)
    [ -z "${LL_VARS_TOKEN:-}" ] || [ "$GH_TOKEN" = "$LL_VARS_TOKEN" ] || { echo "HTTP 403: Resource not accessible by integration" >&2; exit 1; } ;;
esac
case "$method $args" in
  "POST "*/dispatches*)
    pr=""; head=""
    for a in "$@"; do case "$a" in "inputs[pr]="*) pr=${a#*=} ;; "inputs[head]="*) head=${a#*=} ;; esac; done
    printf 'dispatch %s %s\n' "$pr" "$head" >> "$LL_LOG"; exit 0 ;;
  "GET "*commits/*/statuses*)
    sha=$(printf '%s' "$args" | sed 's#.*commits/\([0-9a-z]*\)/statuses.*#\1#')
    case "$args" in
      *"| length"*) cat "$LL_DIR/gh/status-$sha" 2>/dev/null || echo 0 ;;
      *) printf 'statuses %s\n' "$sha" >> "$LL_LOG"; cat "$LL_DIR/gh/states-$sha" 2>/dev/null ;;
    esac
    exit 0 ;;
  "GET api repos/maya/rooftop-garden --jq .id") echo 1; exit 0 ;;
  "GET api repos/maya/rooftop-garden --jq .default_branch") echo main; exit 0 ;;
  "GET run view "*)
    printf 'view %s\n' "$3" >> "$LL_LOG"; cat "$LL_DIR/gh/view-$3" 2>/dev/null; exit 0 ;;
  "PATCH "*actions/variables/*|"POST "*actions/variables*)
    [ "${LL_WRITE_FAIL:-0}" = 1 ] && { echo "HTTP 403: Resource not accessible by integration" >&2; exit 1; }
    printf 'set %s %s\n' "$name" "$value" >> "$LL_LOG"; printf '%s' "$value" > "$LL_DIR/vars/$name"; exit 0 ;;
  "POST "*/rerun*)
    id=$(printf '%s' "$args" | sed 's#.*actions/runs/\([0-9]*\)/rerun.*#\1#')
    printf 'rerun %s\n' "$id" >> "$LL_LOG"; exit 0 ;;
  "GET "*actions/variables/*)
    v=$(printf '%s' "$args" | sed 's#.*actions/variables/\([A-Z_]*\).*#\1#')
    [ -f "$LL_DIR/vars/$v" ] || { echo "HTTP 404: Not Found" >&2; exit 1; }
    cat "$LL_DIR/vars/$v"; exit 0 ;;
  "GET "*pulls?state=open*)
    [ "${LL_RENEW:-0}" != 1 ] || { printf '%s' "$LL_RENEWED" > "$LL_DIR/vars/CI_LINE_UNTIL"; printf on > "$LL_DIR/vars/CI_LINE"; printf 'renewed by SipNShip\n' >> "$LL_LOG"; }
    cat "$LL_DIR/gh/pulls" 2>/dev/null; exit 0 ;;
  "GET "*workflows/ci.yml/runs?event=pull_request*)
    cat "$LL_DIR/gh/unended" 2>/dev/null; exit 0 ;;
  "GET "*contents/.github/workflows/ci.yml*)
    cat "$LL_DIR/gh/ciyml" 2>/dev/null; exit 0 ;;
  "POST "*/force-cancel*|"POST "*/cancel*)
    id=$(printf '%s' "$args" | sed 's#.*actions/runs/\([0-9]*\)/.*#\1#')
    printf 'cancel %s\n' "$id" >> "$LL_LOG"; exit 0 ;;
  "GET api repos/maya/rooftop-garden/actions/runs/"*" --jq .status") echo completed; exit 0 ;;
  "GET "*workflows/ci.yml/runs*)
    sha=$(printf '%s' "$args" | sed 's#.*head_sha=\([0-9a-z]*\).*#\1#')
    [ "${LL_RUNS_FAIL:-}" != "$sha" ] || { echo "HTTP 502: Bad Gateway" >&2; exit 1; }
    cat "$LL_DIR/gh/run-$sha" 2>/dev/null; exit 0 ;;
  "GET "*/jobs*)
    id=$(printf '%s' "$args" | sed 's#.*actions/runs/\([0-9]*\)/jobs.*#\1#')
    cat "$LL_DIR/gh/jobs-$id" 2>/dev/null; exit 0 ;;
esac
echo "fake gh: no answer for $args" >&2
exit 1
LLGHEOF
  chmod +x "$ll_dir/bin/gh"
  printf '41\taaaa41\n42\tbbbb42\n43\tcccc43\n' > "$ll_dir/gh/pulls"
  printf '501\tcompleted\t1\n' > "$ll_dir/gh/run-aaaa41"
  printf 'classify\tskipped\nchecks\tskipped\nCI passed\tfailure\n' > "$ll_dir/gh/jobs-501"
  printf '502\tcompleted\t2\n' > "$ll_dir/gh/run-bbbb42"
  printf 'classify\tskipped\n' > "$ll_dir/gh/jobs-502"
  printf '503\tcompleted\t1\n' > "$ll_dir/gh/run-cccc43"
  printf 'classify\tsuccess\nchecks\tsuccess\n' > "$ll_dir/gh/jobs-503"
}

ll_first() { ll_v=$(cat); printf "%s" "${ll_v%%|*}"; }

# ll_run SWITCH UNTIL [VAR=VALUE ...]: the live variables (an empty one is
# unset; the queue's mark of heads it sent, CI_LINE_GIVEN, too unless
# ll_keep_given is "yes"), then the lease step as the queue runs it, under sh -e so a command
# that fails on an ordinary path ends it; "LOG|OUTPUT", the output's last
# line "exit N".
ll_run() {
  : > "$ll_dir/log"
  rm -f "$ll_dir/vars/CI_LINE" "$ll_dir/vars/CI_LINE_UNTIL"
  [ "${ll_keep_given:-}" = yes ] || rm -f "$ll_dir/vars/CI_LINE_GIVEN"
  [ -z "$1" ] || printf '%s' "$1" > "$ll_dir/vars/CI_LINE"
  [ -z "$2" ] || printf '%s' "$2" > "$ll_dir/vars/CI_LINE_UNTIL"
  shift 2
  (
    export PATH="$ll_dir/bin:$PATH" LL_LOG="$ll_dir/log" LL_DIR="$ll_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow QUEUE_MERGE_TOKEN=queue
    for kv in "$@"; do export "$kv"; done
    out=$(sh -e "$root/templates/scripts/ci/queue/line-lease.sh" 2>&1; echo "exit $?")
    printf '%s|%s' "$(tr '\n' ';' < "$ll_dir/log")" "$out"
  )
}
