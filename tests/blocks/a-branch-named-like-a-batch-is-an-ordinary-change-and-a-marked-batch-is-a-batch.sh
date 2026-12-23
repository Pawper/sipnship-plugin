section 'a branch named like a batch is an ordinary change, and a batch is known by the queue mark, new or old (queue)'
. "$root/templates/scripts/ci/batch-lib.sh"; . "$root/templates/scripts/ci/gate-lib.sh"
# The rooftop-garden app: Maya's change about batches of tomato seedlings sits on a branch called batch-seedlings.
bl_plain='Water the rooftop tomatoes at dawn. Closes #12'
bl_new='<!-- merge-queue:batch -->
One integration run for the pull requests below: 41, 42'
bl_old='One integration run for the pull requests below: 41, 42'
bl_rush='<!-- merge-queue:rush -->
Rush test head'
eq "a look-alike batch branch is an ordinary change's job" "pr" "$(place_kind pull_request batch-seedlings "$bl_plain")"
eq "a look-alike rush branch is an ordinary change's job" "pr" "$(place_kind pull_request rush-seedlings "$bl_plain")"
eq "a batch with the queue's mark on the queue's own branch is a batch" "batch" "$(place_kind pull_request batch-2026-12-10-150000 "$bl_new")"
eq "the queue's mark quoted in an ordinary change's text is no batch (#5616)" "pr pr" "$(place_kind pull_request seedlings "$bl_new") $(place_kind pull_request seedlings "$bl_rush")"
eq "a batch opened before the mark is a batch by its first sentence" "batch" "$(place_kind pull_request batch-2026-11-02-1 "$bl_old")"
eq "a rush test head with the queue's mark is a rush head" "rush" "$(place_kind pull_request rush-12-on-main "$bl_rush")"
eq "a text that could not be read falls back to the branch name, as before" "batch" "$(place_kind pull_request batch-2026-11-02-1 unread)"
eq "main's job is still main's" "main" "$(place_kind push '' '')"
bl_pulls=$(printf '1\tfalse\taaa\tbatch-2026-12-10-150000\tbatch\n2\tfalse\tbbb\tbatch-seedlings\t\n3\tfalse\tccc\trush-seedlings\t\n4\tfalse\tddd\trush-52-on-48\trush\n5\ttrue\teee\tseedlings\tbatch\n')
eq "only the marked batch and rush head count as in their checks; look-alikes and drafts do not" "2" "$(landing_now "$bl_pulls")"
eq "a look-alike alone counts no batch" "0" "$(landing_now "$(printf '2\tfalse\tbbb\tbatch-seedlings\t\n')")"
eq "a full run of its own: a look-alike branch alone gets none" "no" "$(full_run_decide batch-seedlings '' app '' "$bl_plain")"
eq "a full run of its own: a marked batch on its own branch gets one; the mark in an ordinary change's text gets none (#5616)" "yes no" "$(full_run_decide batch-2026-12-10-150000 '' app '' "$bl_new") $(full_run_decide seedlings '' app '' "$bl_new")"
eq "a full run of its own: an old batch gets one" "yes" "$(full_run_decide batch-2026-11-02-1 '' app '' "$bl_old")"
eq "a caller that read no text is decided by the name, as before" "yes" "$(full_run_decide batch-2026-11-02-1 '' app '')"
