section 'no machine works for something that has ended (#3659)'
ER_LIB=1; ENDED_RUNS_LIB=1; . "$root/templates/scripts/ci/cancel-ended-runs.sh"; unset ENDED_RUNS_LIB
er_open=$(printf 'beds-fix aaa111\nwater-timer bbb222\n')
eq "a run for an open pull request at its own commit is wanted" "" "$(ended_run_reason beds-fix aaa111 900 2 "$er_open")"
eq "a run for a branch with no open pull request has ended" "its branch has no open pull request" "$(ended_run_reason batch-closed ccc333 900 2 "$er_open")"
eq "a run for an older commit of an open pull request has ended" "a newer commit replaced the one it was for" "$(ended_run_reason beds-fix old000 900 2 "$er_open")"
eq "a batch branch whose pull request is closed has ended, running or not" "its branch has no open pull request" "$(ended_run_reason batch-2026-12-03-1 ddd444 4000 2 "$er_open")"
eq "a run younger than three minutes is never judged, so a pull request just opened keeps its run" "" "$(ended_run_reason new-branch eee555 60 2 "$er_open")"
eq "main's own runs are never touched" "" "$(ended_run_reason main fff666 9000 2 "$er_open")"
eq "a cut-short list of open pull requests judges nothing" "" "$(ended_run_reason batch-closed ccc333 900 100 "$er_open")"
eq "the tick cancels ended runs whether or not a drain holds the lock" "1" "$(sed -n '1,/A drain is running/p' "$root/templates/scripts/ci/queue/keep.sh" | grep -c 'cancel-ended-runs.sh')"
eq "the script reads running runs as well as queued ones" "1" "$(grep -c 'for st in queued in_progress' "$root/templates/scripts/ci/cancel-ended-runs.sh")"
# Closing a batch cancels its run in the same step; a member's run is cancelled the same way.
er_dir=$(mktemp -d); mkdir -p "$er_dir/bin"
cat > "$er_dir/bin/gh" <<'GH'
#!/bin/sh
echo "gh $*" >> "$ER_LOG"
case "$*" in
  *"pulls/9 --jq .head.ref"*) echo batch-2026-12-03-1 ;;
  "run list --branch batch-2026-12-03-1"*) printf '111\n112\n' ;;
  *"actions/runs/11"*"--jq .status"*) echo completed ;;
esac
GH
chmod +x "$er_dir/bin/gh"
er_close() { ER_LOG="$er_dir/log"; export ER_LOG; : > "$ER_LOG"; PATH="$er_dir/bin:$PATH"; gh_write() { gh "$@"; }; queue_note_post() { :; }; sleep() { :; }
  eval "$(sed -n '/^close_pr() {/,/^}/p;/^cancel_branch_runs() {/,/^}/p' "$root/templates/scripts/ci/queue/old-batch.sh")"; "$@"; }
er_out=$(er_close close_pr 9 "Superseded by a new batch")
eq "closing a batch cancels each unfinished run of its branch and says so" "closed batch PR #9: Superseded by a new batch
cancelled run 111 on batch-2026-12-03-1: its pull request #9 was closed
cancelled run 112 on batch-2026-12-03-1: its pull request #9 was closed" "$er_out"
eq "the pull request is closed before its run is cancelled" "1" "$(awk '/-X PATCH/ { p = NR } /run cancel 111/ { c = NR } END { print (p && c && p < c) ? 1 : 0 }' "$er_dir/log")"
eq "a run that has finished is not force-cancelled" "0" "$(grep -c force-cancel "$er_dir/log")"
eq "the batch builder cancels a member's run through the same step" "1" "$(grep -c 'cancel_branch_runs "\$(pr_field "\$pr" 1)"' "$root/templates/scripts/ci/queue/batch.sh")"
mv "$er_dir" "$er_dir.done" 2>/dev/null || true
# The whole script, on a merged branch's run that is still waiting for a machine (#3530): it is cancelled, and the
# run of a pull request still open is left.
er_dir=$(mktemp -d); mkdir -p "$er_dir/bin"
cat > "$er_dir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"-X POST"*) echo "$*" >> "$ER_LOG" ;;
  *"actions/runs?status=queued"*) printf '201 beds-merged ccc333 1\n202 water-timer bbb222 1\n' ;;
  *"pulls?state=open"*) echo "water-timer bbb222" ;;
esac
GH
chmod +x "$er_dir/bin/gh"
er_out=$(PATH="$er_dir/bin:$PATH" ER_LOG="$er_dir/log" GITHUB_REPOSITORY=maya/rooftop-garden sh "$root/templates/scripts/ci/cancel-ended-runs.sh")
eq "a merged branch's queued run is cancelled" "repos/maya/rooftop-garden/actions/runs/201/cancel" "$(awk '{ print $NF }' "$er_dir/log")"
eq "and the log says which and why" "Cancelled run 201 on beds-merged: its branch has no open pull request." "$(printf '%s\n' "$er_out" | head -n 1)"
mv "$er_dir" "$er_dir.done" 2>/dev/null || true
# A deploy starts at once with every other machine busy (#3530): GitHub gives a waiting job to a free machine that
# carries its labels as soon as there is one, so what has to hold is that the kept machine stays free for it, is never
# lent to the checks waiting beside it, and is one no change's check can take.
er_runners=$(printf '1\tgarden-1\tonline\tself-hosted,windows,pr\ttrue\n2\tgarden-2\tonline\tself-hosted,windows,pr\ttrue\n3\tgarden-3\tonline\tself-hosted,windows,kept\tfalse')
# er_free_for LABELS: the free online machines that carry every one of them.
er_free_for() { printf '%s\n' "$er_runners" | awk -F'\t' -v want="$1" '$3 == "online" && $5 != "true" { n = split(want, w, ","); ok = 1; for (i = 1; i <= n; i++) if (index("," $4 ",", "," w[i] ",") == 0) ok = 0; if (ok) print $2 }'; }
er_dir=$(mktemp -d)
er_lent=$(SIPNSHIP_QUEUE_STATE="$er_dir"; flaky_dir=$er_dir; rk_list=$er_runners; rk_want=1; rk_why=; rk_landing=0; rk_online=3
  printf '3\tgarden-3\t1\n' > "$er_dir/kept-idle"
  gh_write() { case "$*" in *"deploy.yml/runs"*status=queued*) echo 1 ;; *"ci.yml/runs?status=queued"*) echo 4 ;; *) echo 0 ;; esac; }
  keep_idle_apply; printf '%s %s' "$rk_want" "$rk_lent")
eq "with a deploy waiting and checks queued, the free kept machine is not lent to them" "1 0" "$er_lent"
eq "the labels stay as they are, so it is still kept" "" "$(kept_label_plan "$er_runners")"
eq "a change's check cannot take it" "" "$(er_free_for self-hosted,windows,pr)"
eq "the deploy's labels find it free" "garden-3" "$(er_free_for self-hosted,windows,kept)"
if [ -f "$root/../.github/workflows/deploy.yml" ]; then
  eq "the deploy's one job asks for the kept machine while one is kept" "1" "$(grep -c 'runs-on: .*CI_KEEP_RUNNER.*"self-hosted","windows","kept"' "$root/../.github/workflows/deploy.yml")"
  eq "and any of the project's machines otherwise, with no shell only Windows has (#6905)" "1 0" "$(grep -c "runs-on: .*|| '\[\"self-hosted\"\]') }}" "$root/../.github/workflows/deploy.yml") $(grep -c 'PROGRA~1' "$root/../.github/workflows/deploy.yml")"
fi
mv "$er_dir" "$er_dir.done" 2>/dev/null || true
block_end
