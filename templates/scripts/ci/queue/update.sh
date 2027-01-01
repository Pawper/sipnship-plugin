#!/bin/sh
# Spec 048, "Making it", "Landing" and "Bundling": bring this project up to a newer SipNShip release and open one change
# for it, which the project's own checks and queue then treat as any other. The drain's ten-minute look runs this when
# it notices a newer release.
#
# Usage, in the drain's checkout: NEWER=X.Y.Z sh scripts/ci/queue/update.sh
#   GH_REPO, GH_TOKEN   the project, and the queue's own sign-in (a change the workflow's token opens starts no checks)
#   UPDATE_SWITCH       "off" turns updates off (the repository variable SIPNSHIP_UPDATES)
#   UPDATE_HOURS        the least time between two updates, 6 unless set (SIPNSHIP_UPDATE_HOURS)
#   UPDATE_PLUGIN_DIR   a plugin already on disk, instead of fetching the release
# A release marked as a fix for something broken does not wait: the public repository's .claude-plugin/last-fix.txt
# names the newest one. An open update whose checks failed an hour ago or more gets them one more try.
#   ACTIONS_TOKEN       the workflow's own token, which may run failed checks again; GH_TOKEN when unset
# It works in a folder of its own beside the checkout, so the drain's checkout is never moved. The sync writes only what
# it always writes: a file the project changed is never replaced, and is asked about once (update-ask.sh). Every way
# out says why and ends green.

# update_older A B: succeeds when release A is older than release B.
update_older() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | head -n 1)" = "$1" ]; }

# update_urgent ON NEWER FIX: succeeds when FIX, the newest release marked as a fix, is one this project (on ON) does
# not have and that NEWER carries. Anything that is not a release number marks nothing.
update_urgent() {
  for uu_v in "$1" "$3"; do case "$uu_v" in ''|*[!0-9.]*) return 1 ;; esac; done
  update_older "$1" "$3" && ! update_older "$2" "$3"
}

# update_newest: the newest release the public repository has tagged (no GitHub Release object is made for one), or
# nothing when it cannot be read.
update_newest() {
  gh api repos/Pawper/sipnship-plugin/git/matching-refs/tags/v --jq '.[].ref' 2>/dev/null | tr -d '\r' | sed 's#^refs/tags/v##' |
    grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1
}

# update_retry_pick NOW: reads runs on standard input, one a line: id, status, conclusion ("none" while going), attempt,
# when it last changed. Prints the ids of those that failed on their first try an hour ago or more.
update_retry_pick() {
  ur_tab=$(printf '\t')
  while IFS="$ur_tab" read -r ur_id ur_status ur_end ur_try ur_at; do
    [ "$ur_status" = completed ] && [ "$ur_try" = 1 ] || continue
    case "$ur_end" in failure|timed_out) ;; *) continue ;; esac
    ur_then=$(date -u -d "$ur_at" +%s 2>/dev/null) || continue
    if [ $(( $1 - ur_then )) -ge 3600 ]; then echo "$ur_id"; fi
  done
}

# update_retry REPO NUMBER: gives the open update's failed checks their one more try. GitHub counts the tries, so
# nothing is recorded here and there is never a third.
update_retry() {
  ry_sha=$(gh api "repos/$1/pulls/$2" --jq .head.sha 2>/dev/null | tr -d '\r') || return 0
  [ -n "$ry_sha" ] || return 0
  gh api "repos/$1/actions/runs?head_sha=$ry_sha&per_page=100" --jq '.workflow_runs[] | [.id, .status, (.conclusion // "none"), .run_attempt, .updated_at] | @tsv' 2>/dev/null |
    tr -d '\r' | update_retry_pick "$(date -u +%s)" | while read -r ry_id; do
      if GH_TOKEN=${ACTIONS_TOKEN:-${GH_TOKEN:-}} gh api -X POST "repos/$1/actions/runs/$ry_id/rerun-failed-jobs" </dev/null >/dev/null 2>&1; then
        echo "The checks of change $2 failed; they are given one more try."
      else
        echo "The checks of change $2 failed and could not be started again; the next look tries."
      fi
    done
}

# update_next NEWER HOURS NOW [URGENT]: reads this project's earlier changes on standard input, newest first, one a line:
# number, branch, state, created at, merged (yes or no), title. Prints "add NUMBER BRANCH", "new BRANCH" or "wait: why".
update_next() {
  un_newer=$1; un_hours=$2; un_now=$3; un_urgent=${4:-}
  un_tab=$(printf '\t'); un_last=""; un_open=""; un_hand=""; un_refused=""
  while IFS="$un_tab" read -r un_n un_ref un_state un_at un_merged un_title; do
    case "$un_ref" in
      template-sync) ;;
      template-sync-*) case "${un_ref#template-sync-}" in
          ''|*[!0-9.]*) [ "$un_state" != open ] || un_hand=$un_n; continue ;;
        esac ;;
      *) continue ;;
    esac
    if [ "$un_state" = open ]; then
      [ -n "$un_open" ] || un_open="$un_n $un_ref"
    elif [ "$un_merged" != yes ] && [ "$un_title" = "Update SipNShip to release $un_newer" ]; then
      un_refused=$un_n
    fi
    [ -n "$un_last" ] || un_last=$un_at
  done
  if [ -n "$un_open" ]; then echo "add $un_open"; return 0; fi
  if [ -n "$un_hand" ]; then echo "wait: an update opened by hand is still open (change $un_hand); one is open at a time."; return 0; fi
  if [ -n "$un_refused" ]; then echo "wait: the update to $un_newer was closed without landing (change $un_refused), so it is not opened again."; return 0; fi
  if [ -n "$un_last" ] && [ "$un_urgent" != yes ]; then
    un_then=$(date -u -d "$un_last" +%s 2>/dev/null) || un_then=""
    if [ -n "$un_then" ] && [ $(( un_now - un_then )) -lt $(( un_hours * 3600 )) ]; then
      echo "wait: the last update was started less than $un_hours hours ago."; return 0
    fi
  fi
  echo "new template-sync-$un_newer"
}

# update_body NEWER DELETED: the change's description. The closes check reads the "Plugin update" line in place of a
# closing line, and the delete check reads "Deletes:".
update_body() {
  printf 'Brings the files SipNShip ships to this project up to release %s. Files this project changed were left as they are.\n\nPlugin update: %s\n' "$1" "$1"
  [ -z "$2" ] || printf '\nDeletes: the release no longer ships %s\n' "$(printf '%s' "$2" | tr '\n' ' ' | sed 's/ *$//')"
}

# update_busy DEFAULT: reads the branches of the runs now queued or going, one a line; succeeds when one is the
# builder's own work, which is any branch but DEFAULT and the update's own.
update_busy() { tr -d '\r' | grep -v -e "^$1\$" -e '^template-sync' -e '^$' | grep -q .; }

update_cleanup() {
  [ -z "${up_tmp:-}" ] || { git worktree remove --force "$up_tmp/copy" >/dev/null 2>&1; rm -rf "$up_tmp"; git worktree prune >/dev/null 2>&1; }
}

update_main() {
  . "$(dirname "$0")/../git-bounded-lib.sh"
  newer=${NEWER:-}
  case "$newer" in ''|*[!0-9.]*) echo "No newer release was named; nothing to update."; return 0 ;; esac
  if [ "${UPDATE_SWITCH:-}" = off ]; then echo "Updates are turned off for this project (SIPNSHIP_UPDATES is off)."; return 0; fi
  hours=${UPDATE_HOURS:-6}; case "$hours" in ''|*[!0-9]*) hours=6 ;; esac
  repo=${GH_REPO:?GH_REPO names the project}
  list=$(gh api "repos/$repo/pulls?state=all&per_page=100&sort=created&direction=desc" --jq '.[] | select(.head.repo.full_name == .base.repo.full_name) | [.number, .head.ref, .state, .created_at, (if .merged_at then "yes" else "no" end), .title] | @tsv') || { echo "The project's changes could not be read; the update waits for the next look."; return 0; }
  on_now=$(tr -d ' \r' < .claude/sipnship-release.txt 2>/dev/null | sed -n 1p)
  fix=$(gh api repos/Pawper/sipnship-plugin/contents/.claude-plugin/last-fix.txt -H 'Accept: application/vnd.github.raw+json' 2>/dev/null | tr -d ' \r' | sed -n 1p)
  urgent=""
  if update_urgent "$on_now" "$newer" "$fix"; then urgent=yes; echo "Release $fix fixes something broken, so this update does not wait."; fi
  next=$(printf '%s\n' "$list" | tr -d '\r' | update_next "$newer" "$hours" "$(date -u +%s)" "$urgent")
  number=""
  case "$next" in
    wait:*) echo "No update is started: ${next#wait: }"; return 0 ;;
    add\ *) rest=${next#add }; number=${rest%% *}; branch=${rest#* } ;;
    *) branch=${next#new } ;;
  esac
  default=$(gh api "repos/$repo" --jq .default_branch 2>/dev/null | tr -d '\r') || default=""
  [ -n "$default" ] || default=main
  # A new update waits while the line is busy with the builder's own work (spec 048, "Bundling"); an open one is
  # still added to. Runs that cannot be read hold nothing back.
  if [ -z "$number" ] && [ -z "$urgent" ] && { gh api "repos/$repo/actions/runs?status=in_progress&per_page=100" --jq '.workflow_runs[].head_branch' 2>/dev/null
      gh api "repos/$repo/actions/runs?status=queued&per_page=100" --jq '.workflow_runs[].head_branch' 2>/dev/null; } | update_busy "$default"; then
    echo "No update is started: the line is busy with your own changes."; return 0
  fi
  git_bounded 300 fetch -q origin "$default" || { echo "The newest $default could not be fetched; the update waits for the next look."; return 0; }
  # A branch already there (an open update, or one pushed whose change could not be opened) is added to, never replaced.
  base="origin/$default"
  if git_bounded 60 ls-remote --exit-code --heads origin "$branch" >/dev/null 2>&1; then
    git_bounded 300 fetch -q origin "+refs/heads/$branch:refs/remotes/origin/$branch" || { echo "The update's branch could not be fetched; it waits for the next look."; return 0; }
    base="origin/$branch"
    on=$(MSYS_NO_PATHCONV=1 git_bounded 60 show "$base:.claude/sipnship-release.txt" 2>/dev/null | tr -d ' \r' | sed -n 1p)
    if [ -n "$number" ] && [ "$on" = "$newer" ]; then update_retry "$repo" "$number"; echo "Change $number already brings this project to $newer."; return 0; fi
  fi
  up_tmp=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/sipnship-update.XXXXXX") || { echo "No folder could be made for the update."; return 0; }
  trap update_cleanup EXIT
  plugin=${UPDATE_PLUGIN_DIR:-}
  if [ -z "$plugin" ]; then
    [ "$(update_newest)" = "$newer" ] || { echo "Release $newer is no longer the newest; the next look takes the newest."; return 0; }
    tag="v$newer"
    plugin="$up_tmp/plugin"
    git_bounded 300 -C "$up_tmp" clone -q --depth 1 --branch "$tag" -c core.autocrlf=false https://github.com/Pawper/sipnship-plugin.git plugin || { echo "Release $newer could not be fetched; the update waits for the next look."; return 0; }
  fi
  git worktree prune >/dev/null 2>&1
  git worktree add -q -B "$branch" "$up_tmp/copy" "$base" || { echo "A copy of the project to update could not be made; it waits for the next look."; return 0; }
  if ! ( cd "$up_tmp/copy" || exit 1
      if [ "$base" != "origin/$default" ] && ! git merge -q --no-edit "origin/$default"; then
        git merge --abort; echo "The update's branch and $default changed the same lines, so nothing was added to it."; exit 1
      fi
      sh "$plugin/scripts/sync/sync-templates.sh" --apply </dev/null ) > "$up_tmp/sync.log" 2>&1; then
    cat "$up_tmp/sync.log"; echo "The update to $newer could not be made; what the sync said is above."; return 0
  fi
  cat "$up_tmp/sync.log"
  if [ -f "$(dirname "$0")/update-ask.sh" ]; then . "$(dirname "$0")/update-ask.sh"; update_ask "$repo" "$up_tmp/sync.log" "$up_tmp/copy"; fi
  if git_bounded 120 diff --quiet "origin/$default" "refs/heads/$branch"; then echo "Release $newer changes nothing this project takes."; return 0; fi
  git_bounded 300 push -q origin "refs/heads/$branch:refs/heads/$branch" || { echo "The update to $newer could not be pushed: the queue's sign-in was not accepted for it."; return 0; }
  title="Update SipNShip to release $newer"
  body=$(update_body "$newer" "$(git_bounded 120 diff --no-renames --diff-filter=D --name-only "origin/$default...refs/heads/$branch")")
  if [ -n "$number" ]; then
    gh api -X PATCH "repos/$repo/pulls/$number" -f title="$title" -f body="$body" --jq .number >/dev/null || { echo "Release $newer was added to change $number, but its title and description could not be rewritten."; return 0; }
    echo "Release $newer was added to change $number."
  else
    number=$(gh api -X POST "repos/$repo/pulls" -f title="$title" -f head="$branch" -f base="$default" -f body="$body" --jq .number) || { echo "The update was pushed to $branch, but its change could not be opened: the queue's sign-in was not accepted for it."; return 0; }
    echo "Change $number brings this project to release $newer."
  fi
}

case "$0" in *update.sh) update_main ;; esac
