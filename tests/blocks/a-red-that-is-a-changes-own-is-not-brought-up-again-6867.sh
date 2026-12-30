section 'a red that is the change itself is not brought up to main again, and its fix is owed (#6867)'
# The case: a change in Maya's rooftop-garden app failed the same two parts on every head. Main landed every few minutes,
# so the queue brought it up each time, and the merge counted as a push, so nobody was ever asked to fix it.
. "$root/templates/scripts/ci/queue/rules-rerun.sh"
ro_t=$(printf '\t')
ro_statuses="CI part: beds${ro_t}failure
CI part: beds${ro_t}pending
CI part: shed${ro_t}error
CI passed${ro_t}failure"
ro_checks="CI passed${ro_t}failure
tests (soil)${ro_t}failure
tests (seeds)${ro_t}success"
eq "what failed is the line's failed parts and the failed jobs, never one not run or the summary" "beds,tests (soil)" "$(red_parts_of "$ro_statuses" "$ro_checks")"
ro_marks=$(red_part_marks "$(red_behind_note abc0 aa1 bb1 'beds,tests (soil)')")
eq "a bring-up records the change's own commit, the head and what failed" "aa1${ro_t}bb1${ro_t}beds,tests (soil)" "$ro_marks"
eq "the same parts failing on the head after the bring-up are the change's own" "yes" "$(red_own "$ro_marks" bb2 aa1 'beds,tests (soil)')"
eq "so are fewer of them, when one did not get to run" "yes" "$(red_own "$ro_marks" bb2 aa1 beds)"
eq "a part that had not failed before may be main's doing" "no" "$(red_own "$ro_marks" bb2 aa1 beds,shed)"
eq "a new commit of its own starts afresh" "no" "$(red_own "$ro_marks" bb2 aa2 beds)"
eq "the head the bring-up was from says nothing of what came after" "no" "$(red_own "$ro_marks" bb1 aa1 beds)"
eq "nothing read, or never brought up, is not its own" "no no" "$(red_own "$ro_marks" bb2 aa1 '') $(red_own '' bb2 aa1 beds)"

# The drain's step: the first red is brought up and marked; the same red after it is said once and left.
ro_dir=$SUITE_TMP_ROOT/red-own; mkdir -p "$ro_dir/bin"
ro_drain() { ( set +e; FAKE=$ro_dir
  . "$root/templates/scripts/ci/queue/rerun.sh"
  rush_unpaused() { printf '%s\n' "$1"; }; update_inflight_block() { :; }; update_inflight_record() { :; }; iso_epoch() { case "$1" in M*) echo 2000 ;; *) echo 1000 ;; esac; }
  pr_field() { case "$2" in 1) echo frost ;; 2) cat "$FAKE/head" ;; esac; }; pr_held() { :; }; say() { echo "$*"; }
  queue_note_post() { printf '%s\n' "$2" >> "$FAKE/said"; }; check_lines() { cat "$FAKE/checks"; }
  gh_write() { echo "update" >> "$FAKE/updates"; }
  gh() { case "$*" in
    *"commits/main"*) echo "abc0${ro_t}M" ;; *compare/*) echo 3 ;; *actions/workflows/*) echo R ;;
    *"/comments?"*) cat "$FAKE/said" 2>/dev/null ;; *"/pulls/61/commits"*) cat "$FAKE/own" ;; *"/statuses?"*) cat "$FAKE/statuses" ;;
  esac; }
  open="61${ro_t}false${ro_t}MERGEABLE${ro_t}red${ro_t}main"; base=main; round=1; QUEUE_HALVING=""
  drain_red_behind ); }
echo aa1 > "$ro_dir/own"; echo bb1 > "$ro_dir/head"; printf 'CI part: beds\tfailure\n' > "$ro_dir/statuses"; : > "$ro_dir/checks"
eq "a first red behind main is brought up" "round 1: #61 was red before main's newest landing; brought up to main and running again." "$(ro_drain)"
echo bb2 > "$ro_dir/head"; sed -i 's/brought-up abc0/brought-up 9990/' "$ro_dir/said"
eq "the same part red again is not brought up, and it is said" "round 1: #61 failed the same checks again after main was brought in; its red is its own, so it is not brought up again." "$(ro_drain)"
eq "it is said once, and brought up once in all" "|1 1" "$(ro_drain)|$(grep -c 'merge-queue:own-red aa1 ' "$ro_dir/said") $(wc -l < "$ro_dir/updates" | tr -d ' ')"
printf 'CI part: beds\tfailure\nCI part: shed\tfailure\n' > "$ro_dir/statuses"
eq "a different part failing after main moved is still brought up" "round 1: #61 was red before main's newest landing; brought up to main and running again." "$(ro_drain)"

# The drive's look: the queue's merge is no push, and a red said to be the change's own is owed a fix while checks run.
cat > "$ro_dir/bin/gh" <<'ROGHEOF'
#!/bin/sh
# A stand-in for gh api: one pull request; its check runs in $FAKE/runs, its notes in $FAKE/said, the head commit's facts in
# $FAKE/commit and its newest commit of its own, "SHA<TAB>EPOCH", in $FAKE/mine.
[ "$1" = auth ] && exit 0
shift; url=
while [ $# -gt 0 ]; do case "$1" in repos/*) url=$1 ;; esac; shift; done
case "$url" in
  "repos/{owner}/{repo}/pulls?state=open"*) printf '61\037bb2\037\037\037\037frost\n' ;;
  "repos/{owner}/{repo}/pulls/61/commits"*) cat "$FAKE/mine" ;;
  "repos/{owner}/{repo}/commits/"*"/check-runs"*) cat "$FAKE/runs" ;;
  "repos/{owner}/{repo}/commits/"*"/statuses"*) ;;
  "repos/{owner}/{repo}/commits/"*) cat "$FAKE/commit" ;;
  "repos/{owner}/{repo}/issues/61/comments"*) cat "$FAKE/said" 2>/dev/null ;;
esac
ROGHEOF
chmod +x "$ro_dir/bin/gh"
ro_look() { (cd "$ro_dir" && FAKE="$ro_dir" PATH="$ro_dir/bin:$PATH" sh "$root/scripts/drive/fix-owed.sh" 2>/dev/null); }
ro_now=$(date +%s)
printf '%s\t2\tweb-flow\n' "$ro_now" > "$ro_dir/commit"; printf 'aa1\t%s\n' "$((ro_now - 3600))" > "$ro_dir/mine"; : > "$ro_dir/said"
printf 'completed\tfailure\ttests (beds)\t71\n' > "$ro_dir/runs"
eq "red on the head the queue merged a moment ago: its fix is owed, the merge being no push" "fix-agent 61" "$(ro_look)"
printf '%s\t1\tmaya\n' "$ro_now" > "$ro_dir/commit"
eq "a commit of its own a moment ago is somebody at work" "" "$(ro_look)"
printf '%s\t2\tweb-flow\n' "$ro_now" > "$ro_dir/commit"; printf 'in_progress\t\ttests (beds)\t72\n' > "$ro_dir/runs"
eq "checks running again with nothing said of them owe nothing" "" "$(ro_look)"
red_own_note aa1 beds > "$ro_dir/said"
eq "once its red is said to be its own, the fix is owed while they run" "fix-agent 61" "$(ro_look)"
printf 'aa2\t%s\n' "$((ro_now - 3600))" > "$ro_dir/mine"
eq "a newer commit of its own ends that" "" "$(ro_look)"
block_end
