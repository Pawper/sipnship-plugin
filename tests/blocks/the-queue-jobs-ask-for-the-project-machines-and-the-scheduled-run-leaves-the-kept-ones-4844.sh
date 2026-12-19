section 'the queue jobs ask for the project machines, and the scheduled run of main leaves the kept ones alone (#4844)'
# Where each job would run is worked out from its own runs-on and shell lines, the way GitHub reads them (tests/runs-on-eval.js).
# The queue's own jobs ask for the project's machines and nothing the keep step moves: a job that asked for "kept" or "pr" could
# find no machine to start on the day the one kept machine went offline, and the drain's keep step, the only thing that moves
# those labels, runs in that very job. What keeps them ahead of a full run of main is that main's scheduled run asks for "pr".
qk_w="$root/../.github/workflows"; qk_t="$root/templates/.github/workflows"; qk_q="$root/templates/scripts/ci/queue"
qk_ev() { node "$root/tests/runs-on-eval.js" "$@"; }
PLAIN='["self-hosted","windows"]'; PR='["self-hosted","windows","pr"]'
GITBASH='C:\PROGRA~1\Git\bin\bash.exe --noprofile --norc -eo pipefail {0}'; BASH_='bash --noprofile --norc -eo pipefail {0}'

# The queue's run, the wake and the notice, the line's lease and the release's publishing ask for the project's machines, with
# machines kept, none kept, the variable unset or "never".
for qk_j in "queue-drain.yml drain-windows" "queue-wake.yml wake" "queue-wake.yml notice" "line-lease.yml lease" "plugin-release.yml publish"; do
  qk_f=${qk_j% *}; qk_n=${qk_j#* }
  eq "$qk_n ($qk_f): the project's machines whatever CI_KEEP_RUNNER says, never a label the keep step moves" "[self-hosted,windows] [self-hosted,windows] [self-hosted,windows] [self-hosted,windows]" "$(for qk_v in CI_KEEP_RUNNER=on CI_KEEP_RUNNER=off CI_KEEP_RUNNER=never UNRELATED=1; do qk_ev "$qk_w/$qk_f" "$qk_n" runs-on x "$qk_v" | tr -d " \"" | tr "\n" " "; done | sed "s/ $//")"
done

# The day the one kept machine goes offline, read with the queue's own label rules: nothing online carries "kept", every online
# machine carries the project's labels, and only a drain's keep step moves the role to a machine that is up.
qk_runners=$(printf '1\tsipnship\toffline\tself-hosted,windows,kept\n2\tsipnship-2\tonline\tself-hosted,windows,pr\n3\tsipnship-3\tonline\tself-hosted,windows,pr\n')
qk_online() { printf '%s\n' "$qk_runners" | awk -F'\t' -v want="$1" '$3 == "online" { ok = 1; n = split(want, w, ","); for (i = 1; i <= n; i++) if (index("," $4 ",", "," w[i] ",") == 0) ok = 0; c += ok } END { print c + 0 }'; }
qk_plan=$( . "$qk_q/rules-requests.sh"; runner_label_plan "$qk_runners" 1 | tr '\t\n' ' ;')
eq "with the kept machine offline, a job asking for \"kept\" has no machine online and a plain one has them all" "0 2" "$(qk_online self-hosted,windows,kept) $(qk_online self-hosted,windows)"
eq "and the role moves only when a drain's keep step runs: it gives the offline one pr and takes it off the oldest online machine" "add 1 sipnship;remove 2 sipnship-2;" "$qk_plan"

# The queue's own way when the owner names where its run goes: a Linux label sends the wake, the notice and the lease there,
# with that machine's bash. The setting is the owner's, never written here.
for qk_j in "queue-wake.yml wake" "queue-wake.yml notice" "line-lease.yml lease"; do
  qk_f=${qk_j% *}; qk_n=${qk_j#* }
  eq "$qk_n: a queue run set to a Linux label goes to that machine" '["self-hosted","linux"]' "$(qk_ev "$qk_w/$qk_f" "$qk_n" runs-on x QUEUE_RUNS_ON=linux)"
  eq "$qk_n: and its steps run through the Linux bash, not Git's on Windows" "$BASH_" "$(qk_ev "$qk_w/$qk_f" "$qk_n" shell x QUEUE_RUNS_ON=linux)"
  eq "$qk_n: with no such setting its steps run through Git's bash on Windows" "$GITBASH" "$(qk_ev "$qk_w/$qk_f" "$qk_n" shell x)"
done
eq "a list the owner writes for the queue is read as written" '["self-hosted","linux","fast"]' "$(qk_ev "$qk_w/queue-wake.yml" wake runs-on x 'QUEUE_RUNS_ON=["self-hosted","linux","fast"]')"
eq "a Windows label the owner names keeps the wake on the project's machines" "$PLAIN" "$(qk_ev "$qk_w/queue-wake.yml" wake runs-on x QUEUE_RUNS_ON=windows)"

# Main's scheduled full run leaves the machines kept for landing alone; main's own check after a landing, a batch, a change and a
# project with nothing kept are as they were.
eq "the scheduled full run of main asks for the pull request machines while machines are kept" "$PR" "$(qk_ev "$qk_w/ci.yml" tests runs-on schedule CI_KEEP_RUNNER=on)"
eq "it takes any machine when none is kept, and when the variable says never" "$PLAIN $PLAIN" "$(qk_ev "$qk_w/ci.yml" tests runs-on schedule CI_KEEP_RUNNER=off) $(qk_ev "$qk_w/ci.yml" tests runs-on schedule CI_KEEP_RUNNER=never)"
eq "main's own check after a landing may still take a kept machine" "$PLAIN" "$(qk_ev "$qk_w/ci.yml" tests runs-on push CI_KEEP_RUNNER=on)"
eq "a change's own checks ask for the pull request machines as before" "$PR" "$(qk_ev "$qk_w/ci.yml" tests runs-on pull_request CI_KEEP_RUNNER=on)"
# It can run slower but never wait for good: the keep count leaves at least one online machine with the pull request label, from
# one machine online to twelve, whatever waits green and however many batches are in their checks.
qk_floor=$( . "$qk_q/rules-requests.sh"; qk_min=99
  for qk_o in 1 2 3 4 5 6 7 8 9 10 11 12; do for qk_g in 0 1 3; do for qk_l in 0 1 2; do
    qk_left=$(( qk_o - $(keep_count "$qk_o" "$qk_g" "$qk_l") )); [ "$qk_left" -ge "$qk_min" ] || qk_min=$qk_left
  done; done; done; echo "$qk_min" )
eq "with any number of machines kept the keep count leaves at least one with the pull request label" "1" "$qk_floor"

# The templates carry the same lines, with the project's machines left to the sync: filled as this project fills them they are the
# repository's copies, and unfilled again they are the templates (so a project whose copy came from the sync is not called edited).
qk_same=$( . "$root/scripts/sync/sync-lib.sh"
  for qk_f in queue-wake.yml line-lease.yml; do
    qk_filled=$(filled_text "$(cat "$qk_t/$qk_f")" '[self-hosted, windows]' "'$GITBASH'")
    qk_back=$(unfill_text "$qk_filled" '[self-hosted, windows]' "'$GITBASH'")
    printf '%s %s\n' "$(printf '%s\n' "$qk_filled" | tr -d '\r' | cmp -s - "$qk_w/$qk_f" && echo same || echo differs)" "$([ "$qk_back" = "$(cat "$qk_t/$qk_f")" ] && echo round || echo lost)"
  done | sort | uniq -c | tr -s ' ' | tr '\n' ';')
eq "the templates filled as this project fills them are this repository's copies, and unfill back to the templates" " 2 same round;" "$qk_same"
eq "the queue's own drain file is the same in the template and in this repository" "yes" "$(cmp -s "$qk_t/queue-drain.yml" "$qk_w/queue-drain.yml" && echo yes || echo no)"
unset qk_f qk_n qk_j qk_w qk_t qk_q qk_runners qk_plan qk_floor qk_same PLAIN PR GITBASH BASH_
unset -f qk_ev qk_online
