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
eq "a release marked as a fix does not wait six hours" "new template-sync-1.2.0" "$(printf '7\ttemplate-sync-1.1.0\tclosed\t2026-10-10T07:00:00Z\tyes\tUpdate SipNShip to release 1.1.0\n' | update_next 1.2.0 6 "$mu_now" yes)"
mu_urgent() { if update_urgent "$1" "$2" "$3"; then echo yes; else echo no; fi; }
eq "a fix this project lacks is urgent, by number and not by text" "yes yes" "$(mu_urgent 0.43.9 0.43.100 0.43.100) $(mu_urgent 0.43.9 0.43.100 0.43.10)"
eq "a fix it already has, one the release does not carry, and no mark are not" "no no no no" "$(mu_urgent 1.1.0 1.2.0 1.1.0) $(mu_urgent 1.1.0 1.2.0 1.3.0) $(mu_urgent 1.1.0 1.2.0 '{"message":"Not Found"}') $(mu_urgent '' 1.2.0 1.2.0)"
mu_runs() { printf '%b' "$1" | update_retry_pick "$mu_now"; }
eq "only a first try that failed an hour ago or more is tried again" "1 6" "$(echo $(mu_runs '1\tcompleted\tfailure\t1\t2026-10-10T11:00:00Z\n2\tcompleted\tfailure\t1\t2026-10-10T11:01:00Z\n3\tcompleted\tfailure\t2\t2026-10-10T08:00:00Z\n4\tcompleted\tsuccess\t1\t2026-10-10T08:00:00Z\n5\tin_progress\tnone\t1\t2026-10-10T08:00:00Z\n6\tcompleted\ttimed_out\t1\t2026-10-10T08:00:00Z\n7\tcompleted\tcancelled\t1\t2026-10-10T08:00:00Z\n'))"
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
  *"contents/.claude-plugin/last-fix.txt"*) cat "$MU_FIX" 2>/dev/null || { echo '{"message":"Not Found"}'; exit 1; } ;;
  *"pulls/12 --jq .head.sha"*) echo abc123 ;;
  *"actions/runs?head_sha=abc123"*) cat "$MU_CHECKS" 2>/dev/null ;;
  *rerun-failed-jobs*) printf 'token %s\n' "$GH_TOKEN" >> "$MU_LOG" ;;
  *"issues?labels=update-ask"*) cat "${MU_ASKED:-/dev/null}" ;;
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
  ( cd "$mu/project" && PATH="$mu/bin:$PATH" MU_LOG="$mu/log" MU_PULLS="$mu/pulls" MU_RUNS="$mu/runs" MU_FIX="$mu/fix" MU_CHECKS="$mu/checks" GH_TOKEN=app ACTIONS_TOKEN=workflow GH_REPO=maya/rooftop-garden \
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
printf '90\tcompleted\tfailure\t1\t2026-10-01T08:00:00Z\n' > "$mu/checks"; : > "$mu/log"
eq "an open update whose checks failed gets one more try" "The checks of change 12 failed; they are given one more try.|Change 12 already brings this project to 1.2.0." "$(mu_run 1.2.0 | paste -sd '|' -)"
eq "asked with the workflow's token" "1 token workflow" "$(grep -c -- '-X POST repos/maya/rooftop-garden/actions/runs/90/rerun-failed-jobs' "$mu/log") $(grep '^token' "$mu/log")"
rm -f "$mu/checks"
mu_before=$(git -C "$mu/origin.git" rev-parse template-sync-1.2.0)
eq "a later release is added to the open change" "Release 1.3.0 was added to change 12." "$(mu_run 1.3.0 | tail -n 1)"
eq "as another commit, never a replacement" "1.3.0 yes" "$(git -C "$mu/origin.git" show template-sync-1.2.0:.claude/sipnship-release.txt) $(git -C "$mu/origin.git" merge-base --is-ancestor "$mu_before" template-sync-1.2.0 && echo yes)"
printf '1.2.0\n' > "$mu/fix"; printf 'main\nfix-the-beds\n' > "$mu/runs"; : > "$mu/pulls"
eq "a fix does not wait for the builder's own work" "Release 1.2.0 fixes something broken, so this update does not wait.|Change 12 brings this project to release 1.4.0." "$(mu_run 1.4.0 | grep -e 'does not wait' -e 'brings this project' | paste -sd '|' -)"

# A file the builder changed is left as it is and asked about once (update-ask.sh).
. "$root/templates/scripts/ci/queue/update-ask.sh"
mkdir -p "$mu/project/scripts/ci"
printf 'Plugin 1.4.0. Plugin-owned files here: 3\n  differs:  scripts/a.sh (edited here since it was synced; kept unless --force)\n  differs:  scripts/b.sh\n  differs:  scripts/c.sh (edited here since it was synced; kept unless --force)\n' > "$mu/sync.log"
printf '# kept\nscripts/c.sh | the roof has no tap | 4\n' > "$mu/project/scripts/ci/template-exceptions.txt"
eq "only a changed file with no written reason to differ is asked about" "scripts/a.sh" "$(update_ask_files "$mu/sync.log" "$mu/project")"
. "$root/templates/scripts/ci/ask-lib.sh"
eq "the ask keeps the ask rule: short names, plain words, one recommended" "one" "$(update_ask_text scripts/a.sh | ask_check)"
rm -f "$mu/project/scripts/ci/template-exceptions.txt"
cat > "$mu/plugin/scripts/sync/sync-templates.sh" <<'FX'
#!/bin/sh
cat "$MU_SYNC_SAYS"
mkdir -p .claude && printf '%s\n' "$NEWER" > .claude/sipnship-release.txt
git add -A && git commit -q -m "Sync to $NEWER"
FX
printf '  differs:  scripts/a.sh (edited here since it was synced; kept unless --force)\n' > "$mu/sync.log"
: > "$mu/pulls"; : > "$mu/log"; : > "$mu/runs"; : > "$mu/asked"
export MU_SYNC_SAYS="$mu/sync.log" MU_ASKED="$mu/asked"
mu_said=$(mu_run 1.5.0)
eq "the update asks, and goes on" "1 1" "$(printf '%s\n' "$mu_said" | grep -c '^Issue 12 asks what to do with your own changes.$') $(printf '%s\n' "$mu_said" | grep -c '^Change 12 brings this project to release 1.5.0.$')"
eq "the ask is posted before the issue is set to waiting" "comments labels" "$(grep -o 'issues/12/[a-z]*' "$mu/log" | sed 's#.*/##' | paste -sd ' ' -)"
printf '<!-- sipnship-update-ask scripts/a.sh -->\n' > "$mu/asked"; : > "$mu/log"
mu_run 1.6.0 >/dev/null
eq "the same file is not asked about again" "0" "$(grep -c -- '-X POST repos/maya/rooftop-garden/issues ' "$mu/log")"
unset MU_SYNC_SAYS MU_ASKED
rm -rf "$mu"

# A release is marked as a fix by the change it carries saying so, never by hand at release time.
mb=$(mktemp -d)
mkdir -p "$mb/plugin/scripts/release" "$mb/plugin/.claude-plugin"
cp "$root/scripts/release/bump.sh" "$mb/plugin/scripts/release/bump.sh"
printf '{\n  "version": "1.1.0"\n}\n' > "$mb/plugin/.claude-plugin/plugin.json"
cp "$mb/plugin/.claude-plugin/plugin.json" "$mb/plugin/package.json"
printf 'Rooftop garden\n' > "$mb/plugin/README.md"
mb_git() { git -C "$mb" -c user.name=t -c user.email=t@example.com "$@"; }
mb_bump() { sh "$mb/plugin/scripts/release/bump.sh" "$1" --no-known >/dev/null 2>&1; cat "$mb/plugin/.claude-plugin/last-fix.txt" 2>/dev/null || echo none; }
git -C "$mb" init -q; mb_git add -A; mb_git commit -q -m start
printf 'beds\n' > "$mb/plugin/beds"; mb_git add -A; mb_git commit -q -m "Water the beds"
eq "a release with no fix in it is not marked" "none" "$(mb_bump 1.2.0)"
mb_git add -A; mb_git commit -q -m "Release the plugin as 1.2.0"
printf 'taps\n' > "$mb/plugin/taps"; mb_git add -A; mb_git commit -q -m "Mend the tap" -m "Release-fix: yes"
eq "a change that says it fixes something broken marks its release" "1.3.0" "$(mb_bump 1.3.0)"
mb_git add -A; mb_git commit -q -m "Release the plugin as 1.3.0"
printf 'more\n' > "$mb/plugin/more"; mb_git add -A; mb_git commit -q -m "Plant more"
eq "and the mark stays on that release through the ones after it" "1.3.0" "$(mb_bump 1.4.0)"
rm -rf "$mb"

mu_wf="$root/templates/.github/workflows/queue-drain.yml"
eq "the drain makes the update when a newer release was noticed, with the queue's sign-in" "1 1" "$(grep -c '^          sh scripts/ci/queue/update.sh$' "$mu_wf") $(grep -c '^          GH_TOKEN: \${{ steps.app.outputs.token }}$' "$mu_wf")"
