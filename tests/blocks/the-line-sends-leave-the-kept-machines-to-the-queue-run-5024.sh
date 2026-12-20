section 'the line sends leave the kept machines to the queue run, and the pass records how long it waited (#5024)'
# A part the line sends runs as a dispatched job; while machines are kept (CI_KEEP_RUNNER on) it asks for the "pr" label like a change's
# own jobs, which the kept machines lack, so the queue's own run (the project's machines, no extra label) always has one to start on.
lk_w="$root/../.github/workflows"
lk_ev() { node "$root/tests/runs-on-eval.js" "$@" | tr -d " \"\r" | tr "\n" " " | sed "s/ $//"; }
eq "a sent part asks for the pull request machines while machines are kept" "[self-hosted,windows,pr]" "$(lk_ev "$lk_w/ci.yml" dispatched runs-on workflow_dispatch CI_KEEP_RUNNER=on)"
eq "it takes any machine when none is kept, never, or the variable is unset" "[self-hosted,windows] [self-hosted,windows] [self-hosted,windows]" "$(lk_ev "$lk_w/ci.yml" dispatched runs-on workflow_dispatch CI_KEEP_RUNNER=off) $(lk_ev "$lk_w/ci.yml" dispatched runs-on workflow_dispatch CI_KEEP_RUNNER=never) $(lk_ev "$lk_w/ci.yml" dispatched runs-on workflow_dispatch UNRELATED=1)"
eq "the queue's first line records the seconds the pass waited for a machine, beside its other timing lines" "1" "$(grep -c 'timing: the pass waited' "$lk_w/queue-drain.yml")"
unset lk_w
unset -f lk_ev
