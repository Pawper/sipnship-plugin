section 'a newer release is made into one update'
# Spec 048, "Making it", "Landing" and "Bundling": scripts/ci/queue/update.sh decides whether to start, add to or wait,
# runs the sync on the update's own branch, pushes it and opens one change.
mu_sh="$root/templates/scripts/ci/queue/update.sh"
. "$mu_sh"
mu_now=$(date -u -d 2026-10-10T12:00:00Z +%s)
mu_next() { printf '%b' "$1" | update_next 1.2.0 6 "$mu_now"; }
eq "no earlier update starts one" "new template-sync-1.2.0" "$(mu_next '3\tfix-the-beds\topen\t2026-10-10T11:00:00Z\tno\tFix the beds\n')"
eq "an open update is added to" "add 4 template-sync-1.1.0" "$(mu_next '4\ttemplate-sync-1.1.0\topen\t2026-10-10T11:00:00Z\tno\tUpdate SipNShip to release 1.1.0\n')"
eq "one opened by hand is waited for" "wait: an update opened by hand is still open (change 5); one is open at a time." "$(mu_next '5\ttemplate-sync-2026-10-09-lf\topen\t2026-10-09T11:00:00Z\tno\tSync\n')"
eq "one closed without landing is not opened again" "wait: the update to 1.2.0 was closed without landing (change 6), so it is not opened again." "$(mu_next '6\ttemplate-sync-1.2.0\tclosed\t2026-10-01T11:00:00Z\tno\tUpdate SipNShip to release 1.2.0\n')"
eq "a new one waits six hours" "wait: the last update was started less than 6 hours ago." "$(mu_next '7\ttemplate-sync-1.1.0\tclosed\t2026-10-10T07:00:00Z\tyes\tUpdate SipNShip to release 1.1.0\n')"
eq "and starts once they have passed" "new template-sync-1.2.0" "$(mu_next '7\ttemplate-sync-1.1.0\tclosed\t2026-10-10T05:00:00Z\tyes\tUpdate SipNShip to release 1.1.0\n')"
eq "a deletion is said for the delete check" "Deletes: the release no longer ships a.sh b.sh" "$(update_body 1.2.0 "$(printf 'a.sh\nb.sh')" | grep '^Deletes:')"

mu=$(mktemp -d)
mkdir -p "$mu/bin" "$mu/plugin/scripts/sync"
# The stand-in sync writes what the real one does: a shipped file and the release record, committed on this branch.
cat > "$mu/plugin/scripts/sync/sync-templates.sh" <<'FX'
#!/bin/sh
mkdir -p .claude scripts
printf 'shipped %s\n' "$NEWER" > scripts/shipped.sh
printf '%s\n' "$NEWER" > .claude/sipnship-release.txt
git add -A && git commit -q -m "Sync to $NEWER"
FX
cat > "$mu/bin/gh" <<'FX'
#!/bin/sh
printf '%s\n' "$*" >> "$MU_LOG"
case "$*" in
  *"pulls?state=all"*) cat "$MU_PULLS" ;;
  *"-X POST"*) echo 12 ;;
  *"-X PATCH"*) echo 12 ;;
  *"actions/runs?status=in_progress"*) cat "$MU_RUNS" 2>/dev/null ;;
  *"actions/runs?status=queued"*) ;;
  *) echo main ;;
esac
FX
chmod +x "$mu/bin/gh"
git init -q --bare "$mu/origin.git"
git clone -q "$mu/origin.git" "$mu/project" 2>/dev/null
(
  cd "$mu/project" || exit 1
  git config user.name t; git config user.email t@example.com
  mkdir -p .claude scripts
  printf '1.1.0\n' > .claude/sipnship-release.txt
  printf 'the builder wrote this\n' > beds.txt
  git add -A; git commit -q -m start; git push -q origin HEAD:main
) >/dev/null 2>&1
: > "$mu/pulls"; : > "$mu/log"
mu_run() {
  ( cd "$mu/project" && PATH="$mu/bin:$PATH" MU_LOG="$mu/log" MU_PULLS="$mu/pulls" MU_RUNS="$mu/runs" GH_REPO=maya/rooftop-garden \
    NEWER="$1" UPDATE_SWITCH="${2:-}" UPDATE_PLUGIN_DIR="$mu/plugin" RUNNER_TEMP="$mu" sh "$mu_sh" 2>&1 )
}
eq "turned off, nothing is asked or made" "Updates are turned off for this project (SIPNSHIP_UPDATES is off).|" "$(mu_run 1.2.0 off)|$(cat "$mu/log")"
printf 'main\nfix-the-beds\n' > "$mu/runs"
eq "a new update waits while the builder's own work is running" "No update is started: the line is busy with your own changes." "$(mu_run 1.2.0 | tail -n 1)"
printf 'main\ntemplate-sync-1.1.0\n' > "$mu/runs"; : > "$mu/log"
eq "a newer release opens one change" "Change 12 brings this project to release 1.2.0." "$(mu_run 1.2.0 | tail -n 1)"
eq "on a branch of its own, pushed" "1.2.0" "$(git -C "$mu/origin.git" show template-sync-1.2.0:.claude/sipnship-release.txt)"
eq "titled for the release" "1" "$(grep -c -- '-X POST repos/maya/rooftop-garden/pulls -f title=Update SipNShip to release 1.2.0 -f head=template-sync-1.2.0 -f base=main' "$mu/log")"
eq "the checkout it ran from is not moved, and no copy is left" "1.1.0 1 0" "$(cat "$mu/project/.claude/sipnship-release.txt") $(git -C "$mu/project" worktree list | grep -c .) $(ls "$mu" | grep -c '^sipnship-update')"
printf '12\ttemplate-sync-1.2.0\topen\t2026-10-10T11:00:00Z\tno\tUpdate SipNShip to release 1.2.0\n' > "$mu/pulls"
eq "the same release again changes nothing" "Change 12 already brings this project to 1.2.0." "$(mu_run 1.2.0)"
mu_before=$(git -C "$mu/origin.git" rev-parse template-sync-1.2.0)
eq "a later release is added to the open change" "Release 1.3.0 was added to change 12." "$(mu_run 1.3.0 | tail -n 1)"
eq "as another commit, never a replacement" "1.3.0 yes" "$(git -C "$mu/origin.git" show template-sync-1.2.0:.claude/sipnship-release.txt) $(git -C "$mu/origin.git" merge-base --is-ancestor "$mu_before" template-sync-1.2.0 && echo yes)"
rm -rf "$mu"

mu_wf="$root/templates/.github/workflows/queue-drain.yml"
eq "the drain makes the update when a newer release was noticed, with the queue's sign-in" "1 1" "$(grep -c '^          sh scripts/ci/queue/update.sh$' "$mu_wf") $(grep -c '^          GH_TOKEN: \${{ steps.app.outputs.token }}$' "$mu_wf")"
