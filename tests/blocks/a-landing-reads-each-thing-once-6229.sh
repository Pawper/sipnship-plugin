section 'a landing reads a member, the open batch and its wake note once each (queue, #6229)'
# The sample project is Maya's rooftop-garden app: batch 900 carries 40 "Water the beds". GitHub is a stub that writes
# down each call.
lr_q="$root/templates/scripts/ci/queue"
lr_dir=$(mktemp -d)
lr_src() {
  . "$root/templates/scripts/ci/batch-lib.sh"
  for lr_f in rules-serial held batch-held lock own-runs old-batch wake-batch; do . "$lr_q/$lr_f.sh"; done
  flaky_dir=$lr_dir/q; mkdir -p "$flaky_dir"; base=main; round=1; here=$root/templates/scripts/ci; QUEUE_HOLD_DESIGNS=off
  say() { :; }
  close_pr() { echo "closed $1"; }
  own_runs_dispatched() { :; }
  own_run_stop() { echo "stopped $1" >> "$lr_dir/stopped"; }
  gh() {
    printf '%s\n' "$*" >> "$lr_dir/gh.calls"
    case "$*" in
      *"/pulls/900 "*) printf 'sha900\n- #40 Water the beds\n' ;;
      *"/pulls/40 "*".state + "*) printf 'open false\t%s\tfalse\tWaters at dawn\t@%s\n' "$(cat "$lr_dir/label" 2>/dev/null || true)" "$(cat "$lr_dir/ref" 2>/dev/null || true)" ;;
      *"/pulls/40 "*) printf 'open\036\036Waters at dawn\n' ;;
      *"actions/runs?branch=beds"*) echo 71 ;;
      *"/issues/900/comments"*) cat "$lr_dir/note" 2>/dev/null || true ;;
    esac
    return 0
  }
}
lr_reset() { rm -rf "$lr_dir"/*; }
lr_run() { (set -e; lr_src; eval "$1") 2>&1; echo "rc=$?"; }
lr_reads() { grep -c -F -- "$1" "$lr_dir/gh.calls" 2>/dev/null || true; }

lr_reset; echo beds > "$lr_dir/ref"
eq "the look just before the merge, and the hold look in it, read each member once" "rc=0 1" "$(lr_run 'batch_members_open 900 40') $(lr_reads '/pulls/40 ')"
lr_run 'stop_landed_runs 40' >/dev/null
eq "stopping a landed member's runs takes the branch that look read, with no read of its own" "1 1 stopped 71" "$(lr_reads '/pulls/40 ') $(lr_reads 'branch=beds') $(cat "$lr_dir/stopped")"
lr_reset
eq "a member from a fork has no branch here to stop runs on" "rc=0 rc=0 1 0" "$(lr_run 'batch_members_open 900 40') $(lr_run 'stop_landed_runs 40') $(lr_reads '/pulls/40 ') $(lr_reads 'branch=')"
lr_reset; echo queue:hold > "$lr_dir/label"
eq "a member held by the time of that look still closes the batch" "$(printf 'closed 900\nrc=1')" "$( (lr_src; set +e; batch_members_open 900 40; echo "rc=$?") )"
lr_reset
eq "an open batch checked for a held change is settled from the same read" "rc=0 1" "$(lr_run 'required_on() { echo pending; }; turn_batch_live() { echo live; }; pr_field() { echo open; }; batch_ring_unstarted() { :; }; batch_left_reopened() { return 1; }; members=""; in_run=""; settled=""; batch_close_held 900 || old_batch_settle 900') $(lr_reads '/pulls/900 ')"
lr_reset; printf '<!-- merge-queue:wake -->\n' > "$lr_dir/note"
eq "a batch left for a wake has its note read once, for whether it was and for what it says" "<!-- merge-queue:wake --> rc=0 1" "$(lr_run 'old_batch_woken 900; n=$(old_batch_wake_note 900); old_batch_wake_note 900' | tr '\n' ' ' | sed 's/ $//') $(lr_reads '/issues/900/comments')"
lr_reset
eq "a note not found is asked for again" "rc=0 2" "$(lr_run 'old_batch_woken 900 || true; old_batch_woken 900 || true') $(lr_reads '/issues/900/comments')"
rm -rf "$lr_dir"
