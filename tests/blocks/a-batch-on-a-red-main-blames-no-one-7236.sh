section 'a batch that fails what main itself fails blames no change (#7236)'
# The sample project is Maya's rooftop-garden app: a note with Windows line endings was pushed straight to main, no
# red-main issue is open, and a batch of #40 "Water the beds" and #42 "Shade the seedlings" goes red on that check.
mm_q="$root/templates/scripts/ci/queue"; mm_t="$root/templates/scripts/ci"; mm_dir=$(mktemp -d)
mm_repo="$mm_dir/garden"
git init -q -b main "$mm_repo"
git -C "$mm_repo" config user.name maya && git -C "$mm_repo" config user.email maya@example.test
mkdir -p "$mm_repo/scripts/ci"
# The project's quick checks, as the queue runs them on main: they fail while the note is there.
printf '%s\n' '#!/bin/sh' 'if [ -f notes.txt ]; then echo "Failed: Fail when a text file has CRLF endings"; echo "  notes.txt"; exit 1; fi' 'echo "Passed: Fail when a text file has CRLF endings"' > "$mm_repo/scripts/ci/checks-local.sh"
echo beds > "$mm_repo/notes.txt"
git -C "$mm_repo" add -A && git -C "$mm_repo" commit -qm "Beds" && git -C "$mm_repo" update-ref refs/remotes/origin/main HEAD

mm_stub() {
  . "$mm_t/run-lib.sh"; . "$mm_q/rules-batch.sh"; . "$mm_q/rules-red.sh"; . "$mm_q/halve.sh"; . "$mm_q/main-check.sh"
  cd "$mm_repo" || exit 1
  flaky_dir=$mm_dir/q; mkdir -p "$flaky_dir"; base=main; QUEUE_WORKTREE="$mm_dir/wt"; here=$mm_t; rules=""; test_one=false
  say() { echo "$*"; }
  latest_run() { printf '501\tcompleted\n'; }
  batch_failed_test() { :; }
  batch_failed_all() { :; }
  batch_failed_why() { echo "job checks"; }
  batch_body_failed() { return 1; }
  red_blames() { echo yes; }
  red_streak_note() { echo streak >> "$mm_dir/calls"; }
  prove_once_on() { echo yes; }
  batch_half_run() { echo "half $*" >> "$mm_dir/calls"; }
  batch_culprit() { :; }
  halving_by_wake() { echo no; }
  batch_suspect() { echo "held $1" >> "$mm_dir/calls"; }
  red_hold() { echo "told $1" >> "$mm_dir/calls"; }
  batch_line() { :; }
  queue_note_post() { :; }
  red_with_say() { :; }
  halving_say() { :; }
  red_batch_main_cause() { :; }
  state_label() { echo state:ready; }
  project_label_form() { echo x; }
  self_issue_say() { echo "issue $1 $2" >> "$mm_dir/calls"; printf '%s\n' "$3" > "$mm_dir/body"; : > "$mm_dir/open"; echo "77 opened"; }
  gh() {
    case "$*" in
      *"issues?labels=ci-red"*) [ ! -f "$mm_dir/open" ] || echo 77 ;;
      *"/actions/runs/501/jobs"*) echo 'Fail when a text file has CRLF endings' ;;
      *"repos/{owner}/{repo} "*full_name*) echo maya/garden ;;
    esac
  }
}
mm_reset() { rm -rf "$mm_dir/q" "$mm_dir/calls" "$mm_dir/body" "$mm_dir/open"; : > "$mm_dir/calls"; }
mm_red() { ( mm_stub; batch_red batch-900 "$(printf "$1")" "" ) 2>&1; }

mm_reset; mm_said=$(mm_red '40\tWater the beds\n42\tShade the seedlings')
eq "a main that fails the same check splits nothing, holds no member and counts no red batch" "0 0 0 0" \
  "$(grep -c '^half' "$mm_dir/calls") $(grep -c '^held' "$mm_dir/calls") $(grep -c '^told' "$mm_dir/calls") $(grep -c '^streak' "$mm_dir/calls")"
eq "the red-main issue is opened once, naming the check and the file at fault" "1 1 1" \
  "$(grep -c '^issue main-red' "$mm_dir/calls") $(grep -c 'Fail when a text file has CRLF endings' "$mm_dir/body" | sed 's/[1-9][0-9]*/1/') $(grep -c '^  notes.txt' "$mm_dir/body")"
eq "and the queue says that no change is blamed" "1 1" \
  "$(printf '%s\n' "$mm_said" | grep -c 'Main itself fails what this batch failed') $(printf '%s\n' "$mm_said" | grep -c 'Main is already red (issue #77)')"

mm_reset; mm_red '40\tWater the beds' > /dev/null
eq "a batch of one is not held either when main is what fails" "0 1" "$(grep -c '^held' "$mm_dir/calls") $(grep -c '^issue' "$mm_dir/calls")"

eq "a repair that names its own issue is picked by the file the check named" "51" \
  "$( ( mm_stub; gh() { case "$*" in *"/issues/77 "*body*) cat "$mm_dir/body" ;; *"/pulls/51/files"*) echo notes.txt ;; *"/pulls/40/files"*) echo scripts/water.sh ;; esac; }; redmain_found 77 "40 51" ) )"

git -C "$mm_repo" rm -q notes.txt && git -C "$mm_repo" commit -qm "Take the note out" && git -C "$mm_repo" update-ref refs/remotes/origin/main HEAD
mm_reset; mm_red '40\tWater the beds\n42\tShade the seedlings' > /dev/null
eq "a main that passes leaves the batch to be halved as before" "1 0 1" \
  "$(grep -c '^half' "$mm_dir/calls") $(grep -c '^issue' "$mm_dir/calls") $(grep -c '^streak' "$mm_dir/calls")"

echo beds > "$mm_repo/notes.txt"; git -C "$mm_repo" add -A && git -C "$mm_repo" commit -qm "Note again" && git -C "$mm_repo" update-ref refs/remotes/origin/main HEAD
mm_reset; mm_said=$(QUEUE_MAIN_CHECK_SECONDS=0; export QUEUE_MAIN_CHECK_SECONDS; mm_red '40\tWater the beds\n42\tShade the seedlings')
eq "a question out of time is not answered: the batch is halved as before, and both the start and that are said" "1 0 1 1" \
  "$(grep -c '^half' "$mm_dir/calls") $(grep -c '^issue' "$mm_dir/calls") $(printf '%s\n' "$mm_said" | grep -c 'Asking whether main fails the same') $(printf '%s\n' "$mm_said" | grep -c 'could not be answered in the time allowed')"

eq "the names both sides failed, and only those" "b" "$( . "$mm_q/main-check.sh"; main_same_names "$(printf 'a\nb')" "$(printf 'b\nc\nb')")"
rm -rf "$mm_dir"
