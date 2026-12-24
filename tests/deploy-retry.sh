# Sourced by run.sh's "check-runs and mergeable_state through REST" block, after the deploy tests. A landed commit
# whose deploy failed, was cancelled or never started is started again at the next drain's end with nothing new
# landed, never twice at once, and not a fourth time by itself. deploy_if_due is called as the drain calls it, as a
# step inside a subshell with set -e on, and the subshell's own end is checked. GitHub is a stub that can fail every
# read and write; the gate and the ships rule are stood in for, since their own tests are elsewhere.
dr_dir=$(mktemp -d); mkdir -p "$dr_dir/p/.claude" "$dr_dir/p/.github/workflows"
printf '{ "target": "runner", "intervalMinutes": 0 }\n' > "$dr_dir/p/.claude/deploy.json"; : > "$dr_dir/p/.github/workflows/deploy.yml"
# dr_run BEGIN MAIN LIVE SHIPS RUNS TRIES [GHFAIL]: what the drain's end says and starts, then "survived".
dr_run() {
  (cd "$dr_dir/p" && set -e; here="$root/templates/scripts/ci"; . "$here/queue/rules-deploy.sh"; . "$here/queue/deploy.sh"
    base=main; flaky_dir=$dr_dir; tried=""; QUEUE_DEPLOY_RUSH=""; DR_MAIN=$2; DR_LIVE=$3; DR_SHIPS=$4; DR_RUNS=$5; DR_TRIES=$6; DR_FAIL=${7:-}
    gitb() { case "$*" in *refs/heads/main*) printf '%s\trefs/heads/main\n' "$DR_MAIN" ;; *refs/deploy/production*) [ -z "$DR_LIVE" ] || printf '%s\trefs/deploy/production\n' "$DR_LIVE" ;; esac; return 0; }
    git() { case "$*" in "cat-file -e"*) return 0 ;; esac; command git "$@"; }
    gh() { [ -z "$DR_FAIL" ] || { echo "HTTP 502" >&2; return 1; }; case "$*" in *QUEUE_DEPLOY_HELD*) echo 0 ;; *event=workflow_dispatch*) echo "$DR_TRIES" ;; *head_sha*) echo "$DR_RUNS" ;; esac; }
    gh_write() { [ -z "$DR_FAIL" ] || return 1; echo "started a Deploy run"; }
    sh() { echo "deploy: due"; }; ships_since() { echo "$DR_SHIPS"; }; skip_rule_said() { echo rule; }
    say() { printf '%s\n' "$*"; }; set_repo_var() { :; }; tag_releases() { :; }; release_not_published_say() { :; }; start_releases() { :; }
    deploy_refused_message() { echo "could not start Deploy"; }
    deploy_if_due "$1"; echo survived) 2>/dev/null | tr '\n' '|'
}
dr_out=$(dr_run m1 m1 l0 build 0 1)
eq "a failed run and nothing new landed: the next drain's end starts it once more, under set -e" "1 1 1" "$(printf '%s' "$dr_out" | grep -c 'landed but is not live') $(printf '%s' "$dr_out" | grep -c 'Started the Deploy workflow') $(printf '%s' "$dr_out" | grep -c 'survived')"
# dr_counts OUT PATTERN...: how many times each pattern is in OUT, on one line.
dr_counts() { dc_o=$1; shift; dc_l=""; for dc_p in "$@"; do dc_l="$dc_l $(printf '%s\n' "$dc_o" | tr '|' '\n' | grep -c "$dc_p")"; done; printf '%s\n' "${dc_l# }"; }
eq "a run for it still waiting or running: none is started" "0 1 1" "$(dr_counts "$(dr_run m1 m1 l0 build 1 1)" 'Started the Deploy workflow' 'waiting or running' '^survived$')"
eq "a commit that ended three runs not live is said, and not started a fourth time by itself" "0 1 1" "$(dr_counts "$(dr_run m1 m1 l0 build 0 3)" 'Started the Deploy workflow' 'not live after 3 Deploy runs that tried' '^survived$')"
eq "main live already: nothing merged, nothing to deploy" "Nothing merged, so nothing to deploy.|survived|" "$(dr_run m1 m1 m1 build 0 0)"
eq "nothing that ships since what is live: nothing merged, nothing to deploy" "Nothing merged, so nothing to deploy.|survived|" "$(dr_run m1 m1 l0 skip 0 0)"
eq "nothing live recorded yet: nothing is started again on a guess" "Nothing merged, so nothing to deploy.|survived|" "$(dr_run m1 m1 '' build 0 0)"
eq "GitHub failing every read and write: the drain's end says so and ends 0" "0 1 1" "$(dr_counts "$(dr_run m1 m1 l0 build 0 0 fail)" 'Started the Deploy workflow' 'could not start Deploy' '^survived$')"
eq "a new landing deploys as before, with no retry said" "0 1" "$(dr_counts "$(dr_run m0 m1 l0 build 0 5)" 'landed but is not live' 'Started the Deploy workflow')"
eq "the tries rule: under three starts again, three or unreadable as said" "|deploy: the last landing is not live after 3 Deploy runs that tried to build it; not started again by itself. Read the last run in Actions, then run Deploy from there, or land a fix.|" "$(. "$root/templates/scripts/ci/queue/rules-deploy.sh"; set -e; printf '%s|' "$(deploy_retry_refusal 1234567890 2)" "$(deploy_retry_refusal 1234567890 3)"; deploy_retry_refusal 1234567890 ''; deploy_retry_refusal 1234567890 x)"
eq "the queue counts runs waiting or running, never one that ended well" "0" "$(sed -n '/^deploy_runs_for()/,/^}/p' "$root/templates/scripts/ci/queue/deploy.sh" | grep -c 'success')"
# deploy_landed: the deploy starts at a landing inside a drain, before the drain proves anything else, and no other
# green change holds it; nothing is asked while main has not moved.
dl_run() {
  (cd "$dr_dir/p" && set -e; here="$root/templates/scripts/ci"; . "$here/queue/deploy.sh"
    base=main; d_seen=$1; DL_MAIN=$2
    gitb() { printf '%s\trefs/heads/main\n' "$DL_MAIN"; }
    deploy_if_due() { echo "deploy from $1 nowait=${QUEUE_DEPLOY_NO_WAIT:-}"; }
    deploy_landed; deploy_landed; echo "seen=$d_seen nowait=${QUEUE_DEPLOY_NO_WAIT:-}") 2>/dev/null | tr '\n' '|'
}
eq "a landing in a drain starts its deploy once, held by no other green change" "deploy from m0 nowait=1|seen=m1 nowait=|" "$(dl_run m0 m1)"
eq "main where the drain last saw it: no deploy asked" "seen=m1 nowait=|" "$(dl_run m1 m1)"
eq "the drain asks at both places a landing can happen" "2" "$(grep -c 'deploy_landed;' "$root/templates/scripts/ci/merge-queue.sh")"
mv "$dr_dir" "$dr_dir.done" 2>/dev/null || true
