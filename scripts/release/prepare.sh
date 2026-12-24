#!/bin/sh
# Prepare the plugin release by script the moment plugin changes sit on main
# with no release open: file the issue, bump the version in its own worktree,
# push the branch and open the pull request. A release cut off after any of
# those steps is finished on the next look under the same issue (an open
# release issue with no pull request is not "open"; only a pull request is),
# one look at a time (the issue is claimed), and an issue a person has in
# progress is left alone. A version gets one issue: when the open issues cannot
# be read nothing is filed, the filing itself names an issue already open for the
# version (ISSUE_OPEN_KEY), and a claim left by a look on this computer that is
# gone is given back at once. No person and no model: the
# drive's wake check runs this before the plan, so a release stops waiting
# for a proposal to be read and approved. Never merges (the queue does) and
# never tags. Prints one line and exits 0 whatever happens:
#   release: nothing to release
#   release: waiting for 2 other plugin changes on the way to main; the release goes with them or in 12 minutes, whichever comes first
#   release: 0.43.55 is already open (#2150)
#   release: 0.43.55 is already open (#2150, another look is finishing it)
#   release: 0.43.55 is already open (#2150, someone is working on it)
#   release: 0.43.55 is open (#2150), but its claim could not be taken (taken: the claim could not be posted); the next look tries again
#   release: opened pull request #2151 for 0.43.55 (issue #2150)
#   release: could not prepare 0.43.55 (why)
#
#   sh plugin/scripts/release/prepare.sh [--dry-run]
#
# Every git call is bounded (PREPARE_GIT_SECONDS, 45 by default, through gitb) and each step prints a line on stderr as it
# starts, so a call that stops answering ends as "could not prepare ... (what timed out)" and shows where. Worst case: no git
# call starts after 240 seconds (PREPARE_TOTAL_SECONDS), and the last one that does ends within 45 plus a 5 second grace
# (PREPARE_GIT_SECONDS), so git holds this script for 290 seconds at most, well inside the wake job's ten minutes.
# Run from the project root. The number is the one past the newer of main's
# version and the newest published tag, as the plan proposes it. Stand-ins
# for the suite: PREPARE_ISSUES (lines "NUMBER<TAB>TITLE", with a third column
# "in-progress" for an issue a person has in progress) and PREPARE_PULLS name
# files instead of asking GitHub; ISSUE_OPEN, PR_OPEN and PREPARE_CLAIM name
# other scripts; PREPARE_WORKTREES names the folder the worktree goes in.
here=$(cd "$(dirname "$0")" && pwd)
plugin=$(cd "$here/../.." && pwd)
dry=no; [ "$1" = --dry-run ] && dry=yes
. "$plugin/hooks/scripts/lib.sh"
. "$plugin/hooks/scripts/session-brief-versions.sh"
[ -f "$plugin/templates/scripts/ci/git-bounded-lib.sh" ] && . "$plugin/templates/scripts/ci/git-bounded-lib.sh"
. "$plugin/scripts/drive/drive-lib.sh"
. "$plugin/scripts/drive/release-lib.sh"
say() { echo "release: $*"; exit 0; }
# The claim helpers come first: a git call that times out gives the claim back (once there is one).
claim=${PREPARE_CLAIM:-$plugin/scripts/drive/claim.sh}
token=
release_claim() { [ -z "$token" ] || [ -z "$issue" ] || sh "$claim" "$issue" release "$token" "$1" >/dev/null 2>&1 || true; }
fail() { release_claim "the release could not be finished: $1"; say "could not prepare $next ($1)"; }
# One line on stderr as each step starts, so a step that stops answering shows where in the log (the one result line stays on
# stdout, which is all the wake check keeps).
step() { echo "release step: $*" >&2; }
# Every git call of this script is bounded, so one that stops answering (a lock, a stalled network, a sign-in prompt) ends
# with a plain reason inside the bound, never the wake's own ten-minute cancel. gitb (git-bounded-lib.sh) does the ending;
# where that file is missing git runs as it was. gtry DESC ARGS...: runs git ARGS, leaves its output in $gout and its
# status in $grc, and a call that ran out of time ends the whole try with "DESC timed out" (the next look carries on).
gsecs=${PREPARE_GIT_SECONDS:-45}
# And the whole of it has a budget: no git call is started once PREPARE_TOTAL_SECONDS (240) have gone by since the start.
gstart=$(date +%s); gtotal=${PREPARE_TOTAL_SECONDS:-240}
gb() { if type gitb >/dev/null 2>&1; then GIT_BOUND_SECONDS=$gsecs gitb "$@"; else git "$@"; fi; }
gtry() {
  gdesc=$1; shift
  [ $(( $(date +%s) - gstart )) -lt "$gtotal" ] || fail "ran out of time before $gdesc${issue:+ (issue #$issue)}"
  step "$gdesc"
  gout=$(gb "$@" 2>/dev/null); grc=$?
  case "$grc" in 124|137) fail "$gdesc timed out after ${gsecs}s${issue:+ (issue #$issue)}" ;; esac
  return 0
}

ref=$(release_ref)
cur=$(newer_plugin_version "$(plugin_version_at "$ref")" "$(published_plugin_version)")
count=$(plugin_unreleased_count "$ref")
next=$(next_patch "$cur")
case "$count" in ''|0|*[!0-9]*) say "nothing to release" ;; esac
[ -n "$next" ] || say "nothing to release (no version to count from)"
# One release carries every plugin change landed since the last: it waits while others are on their way, never past the gap (#3813).
wait_why=$(release_wait_reason "$ref"); [ -z "$wait_why" ] || say "$wait_why"

# One REST call for the open issues and pull requests (the issues list holds both): "NUMBER<TAB>TITLE<TAB>KIND<TAB>PERSON",
# KIND "issue" or "pull", PERSON "yes" when the issue is marked in progress. Any whose title names the number and says
# plugin or release is the release. Stand-ins: PREPARE_ISSUES lines are "NUMBER<TAB>TITLE[<TAB>in-progress]", PREPARE_PULLS
# lines "NUMBER<TAB>TITLE".
read_items() {
  if [ -n "${PREPARE_ISSUES:-}" ]; then
    items=$( { tr -d '\r' < "$PREPARE_ISSUES" | awk -F'\t' 'NF { print $1 "\t" $2 "\tissue\t" ($3 == "in-progress" ? "yes" : "no") }'
               [ -f "${PREPARE_PULLS:-/dev/null}" ] && tr -d '\r' < "$PREPARE_PULLS" | awk -F'\t' 'NF { print $1 "\t" $2 "\tpull\tno" }'; } 2>/dev/null )
  else
    # A list that could not be read is not an empty one: reading it as "nothing open" would file a second issue for a version.
    ri_rows=$(gh api "repos/{owner}/{repo}/issues?state=open&per_page=100" --paginate --jq '.[] | [.number, .title, (if .pull_request then "pull" else "issue" end), (if ([.labels[].name] | index("state:in-progress")) then "yes" else "no" end)] | @tsv' 2>/dev/null) || fail "the open issues could not be read${issue:+ (issue #$issue)}"
    items=$(printf '%s\n' "$ri_rows" | tr -d '\r')
  fi
}
read_items
# find_open KIND PERSON: the first open item of that kind (and, for PERSON yes or no, marked or not) naming the number.
find_open() {
  printf '%s\n' "$items" | awk -F'\t' -v v="$next" -v kind="$1" -v person="$2" '
    $3 != kind || (person != "any" && $4 != person) { next }
    { s = $2; i = index(s, v); if (!i) next
      c = substr(s, i + length(v), 1)
      if (c ~ /[0-9]/ || (c == "." && substr(s, i + length(v) + 1, 1) ~ /[0-9]/)) next
      if (tolower(s) !~ /(plugin|release)/) next
      print $1; exit }'
}
# find_all KIND: every open item of that kind naming the number, one per line (the duplicates of a release issue, #5556).
# An issue a person has in progress is never listed.
find_all() {
  printf '%s\n' "$items" | awk -F'\t' -v v="$next" -v kind="$1" '
    $3 != kind || $4 == "yes" { next }
    { s = $2; i = index(s, v); if (!i) next
      c = substr(s, i + length(v), 1)
      if (c ~ /[0-9]/ || (c == "." && substr(s, i + length(v) + 1, 1) ~ /[0-9]/)) next
      if (tolower(s) !~ /(plugin|release)/) next
      print $1 }'
}
# close_duplicates KEPT: closes every other open release issue for this version, each with one plain comment. PREPARE_CLOSE
# (a script run with NUMBER KEPT) stands in for the REST calls.
close_duplicates() {
  for cd_n in $(find_all issue); do
    [ "$cd_n" != "$1" ] || continue
    if [ -n "${PREPARE_CLOSE:-}" ]; then sh "$PREPARE_CLOSE" "$cd_n" "$1" >/dev/null 2>&1 || true
    else
      gh api "repos/{owner}/{repo}/issues/$cd_n/comments" -f body="This release is already filed as #$1; closing this copy so there is one." >/dev/null 2>&1 || true
      gh api -X PATCH "repos/{owner}/{repo}/issues/$cd_n" -f state=closed -f state_reason=not_planned >/dev/null 2>&1 || true
    fi
  done
}
# landed_issue: a release issue for this version closed within PREPARE_LANDED_MINUTES (120), which a landed release's pull
# request does. One REST read, only when no issue is open and one is about to be filed. PREPARE_LANDED (lines
# "NUMBER<TAB>TITLE") stands in for it.
landed_issue() {
  if [ -n "${PREPARE_LANDED:-}" ]; then li_items=$(tr -d '\r' < "$PREPARE_LANDED" 2>/dev/null)
  else
    li_since=$(date -u -d "-${PREPARE_LANDED_MINUTES:-120} minutes" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || return 0
    li_items=$(gh api "repos/{owner}/{repo}/issues?state=closed&per_page=30&sort=updated&direction=desc&since=$li_since" --jq '.[] | select(.pull_request == null) | select(.closed_at >= "'"$li_since"'") | [.number, .title] | @tsv' 2>/dev/null | tr -d '\r')
  fi
  printf '%s\n' "$li_items" | awk -F'\t' -v v="$next" '
    { s = $2; i = index(s, v); if (!i) next
      c = substr(s, i + length(v), 1)
      if (c ~ /[0-9]/ || (c == "." && substr(s, i + length(v) + 1, 1) ~ /[0-9]/)) next
      if (tolower(s) !~ /(plugin|release)/) next
      print $1; exit }'
}
# A release is really open only with a pull request; a pushed branch or an issue alone is a cut that is finished below.
open=$(find_open pull any)
[ -z "$open" ] || say "$next is already open (#$open)"
branch="release-$(printf '%s' "$next" | tr . -)"
pushed=no
gtry "looking for the branch $branch on origin" ls-remote --exit-code --heads origin "$branch"
[ "$grc" != 0 ] || pushed=yes
issue=$(find_open issue no)
if [ -z "$issue" ]; then
  # Marked in progress: a person is on it, and it is not taken over. (A branch of ours means the issue is ours to finish.)
  someone=$(find_open issue yes)
  if [ -n "$someone" ]; then
    [ "$pushed" = yes ] || say "$next is already open (#$someone, someone is working on it)"
    issue=$someone
  fi
fi
# A pull request of this branch that a person closed without merging is their no: it is not opened again. One REST read, only
# for a branch that is already pushed. PREPARE_CLOSED (lines "NUMBER<TAB>BRANCH") stands in for it.
if [ "$pushed" = yes ]; then
  if [ -n "${PREPARE_CLOSED:-}" ]; then closed=$(tr -d '\r' < "$PREPARE_CLOSED" 2>/dev/null | awk -F'\t' -v b="$branch" '$2 == b { print $1; exit }')
  else closed=$(gh api "repos/{owner}/{repo}/pulls?state=closed&per_page=100&sort=updated&direction=desc" --jq ".[] | select(.head.ref == \"$branch\" and .merged_at == null) | .number" 2>/dev/null | head -n 1 | tr -d '\r'); fi
  [ -z "$closed" ] || say "$next was closed by hand (#$closed), so it is left alone"
fi
if [ -z "$issue" ] && [ "$pushed" = no ]; then
  landed=$(landed_issue)
  [ -z "$landed" ] || say "$next is already finished (#$landed landed just now)"
fi
if [ -n "$issue" ] && [ "$dry" = no ]; then close_duplicates "$issue"; fi
if [ "$dry" = yes ]; then
  if [ -n "$issue" ] || [ "$pushed" = yes ]; then say "would finish $next${issue:+ under issue #$issue}"; fi
  say "would prepare $next ($count plugin changes unreleased)"
fi

# stale_claim_freed: gives back the claim that holds the release when it is old enough and nothing was pushed for it.
stale_claim_freed() {
  [ "$pushed" = no ] || return 1
  sc_h=$(sh "$claim" "$issue" holder 2>/dev/null | tr -d '\r' | head -n 1)
  sc_t=$(printf '%s' "$sc_h" | cut -f1); sc_a=$(printf '%s' "$sc_h" | cut -f2)
  case "$sc_a" in ''|*[!0-9]*) return 1 ;; esac
  [ -n "$sc_t" ] && [ "$sc_a" -ge $(( ${PREPARE_STALE_MINUTES:-30} * 60 )) ] || return 1
  sh "$claim" "$issue" release "$sc_t" "a release look took over a claim that had done nothing for $((sc_a / 60)) minutes" >/dev/null 2>&1
}
# Each try at the claim is noted before it is made, "ISSUE TOKEN PROCESS", so a look cut at any point after that is known.
claims_made=.scratch/drive/release-claims.txt
# dead_claim_freed: gives back the claim that holds the release when a look on this computer made it and that look is gone,
# so the next look finishes a cut release instead of waiting for the claim to age.
dead_claim_freed() {
  dc_t=$(sh "$claim" "$issue" holder 2>/dev/null | tr -d '\r' | head -n 1 | cut -f1)
  [ -n "$dc_t" ] || return 1
  dc_p=$(awk -v i="$issue" -v t="$dc_t" '$1 == i && $2 == t { p = $3 } END { print p }' "$claims_made" 2>/dev/null)
  [ -n "$dc_p" ] && ! kill -0 "$dc_p" 2>/dev/null || return 1
  sh "$claim" "$issue" release "$dc_t" >/dev/null 2>&1
}
# take_claim: one look at a time finishes a release. A claim another look holds, or a try still running, is left alone.
take_claim() {
  # Only a claim someone else holds says another look is finishing it. A claim that failed for anything else (the issue or the
  # comment could not be read or posted, the claim gave no answer) says so, with what it said, and the next look tries again.
  # A claim held for PREPARE_STALE_MINUTES (30: a look or two) with no branch pushed and no pull request is no one's work: it
  # is given back and the claim is taken once more, so a release is never held by a look that is gone (#4861).
  tc_tries=0
  tc_mine="$$-$(date +%s)"
  mkdir -p .scratch/drive && echo "$issue $tc_mine $$" >> "$claims_made"
  while :; do
    tc_out=$(ISSUE_OPEN_KEY="release-$next" sh "$claim" "$issue" claim "$tc_mine" 2>&1) && break
    tc_why=$(printf '%s\n' "$tc_out" | tr -d '\r' | sed -n '1p' | cut -c1-160)
    case "$tc_why" in
      taken:*"could not"*|taken:*"cannot be"*|"") say "$next is open (#$issue), but its claim could not be taken (${tc_why:-no answer from the claim}); the next look tries again" ;;
    esac
    tc_tries=$((tc_tries + 1))
    if [ "$tc_tries" -le 1 ] && { dead_claim_freed || stale_claim_freed; }; then continue; fi
    say "$next is already open (#$issue, another look is finishing it)"
  done
  token=$(printf '%s\n' "$tc_out" | sed -n 's/^claimed \([^ ]*\).*/\1/p' | head -n 1)
}

if [ -n "$issue" ]; then
  # PREPARE_HOLD (a script) stands in for the moment between the first read and the claim, which another look can fill.
  [ -z "${PREPARE_HOLD:-}" ] || sh "$PREPARE_HOLD"
  take_claim
  # The lists above were read before the claim, and another look may have finished the release since (opened its pull
  # request and given the claim back). One more read, only on the way that goes on to make something.
  read_items
  open=$(find_open pull any)
  if [ -n "$open" ]; then release_claim "the release is already open"; say "$next is already open (#$open)"; fi
  if [ -z "$(find_open issue any)" ]; then release_claim "the release's issue is no longer open"; say "$next is already finished (#$issue is no longer open)"; fi
else
  mkdir -p .scratch
  cat > .scratch/release-issue.md <<EOF
Touches: plugin/scripts/release/ plugin/.claude-plugin/plugin.json plugin/package.json

Release the plugin as $next: $count plugin changes sit on main with no release open. Prepared by the drive's wake check: the version bump and the pull request come with this issue.

Spec: specs/constitution.md
EOF
  out=$(ISSUE_OPEN_KEY="release-$next" sh "${ISSUE_OPEN:-scripts/issue-open.sh}" "Release the plugin as $next" .scratch/release-issue.md state:ready 2>&1) || fail "the issue could not be filed: $(printf '%s' "$out" | tail -n 1)"
  issue=$(printf '%s\n' "$out" | sed -n 's/^Filed issue #\([0-9][0-9]*\).*/\1/p' | head -n 1)
  [ -n "$issue" ] || fail "the issue number was not read from: $(printf '%s' "$out" | tail -n 1)"
  take_claim
fi

# The work copy. A try cut off earlier is carried on, never a reason to stop: a worktree of the branch is used as it is, a
# branch with no worktree gets one, a branch pushed and not here is fetched, and a folder in the way that is no worktree is
# moved aside (nothing is deleted).
root=$(git rev-parse --show-toplevel)
base=${PREPARE_WORKTREES:-$(dirname "$root")/worktrees/$(basename "$root")}
mkdir -p "$base"
gtry "tidying the worktree list" worktree prune
gtry "fetching main" fetch -q origin main
gtry "listing the worktrees" worktree list --porcelain
wt=$(printf '%s\n' "$gout" | awk -v b="refs/heads/$branch" '$1 == "worktree" { w = substr($0, 10) } $1 == "branch" && $2 == b { print w; exit }')
if [ -z "$wt" ] || [ ! -d "$wt" ]; then
  wt="$base/$branch"
  if [ -e "$wt" ]; then
    n=1; while [ -e "$wt.aside-$n" ]; do n=$((n + 1)); done
    mv "$wt" "$wt.aside-$n" || fail "the folder $wt is in the way and could not be moved aside, for issue #$issue"
  fi
  gtry "looking for the branch $branch here" rev-parse -q --verify "refs/heads/$branch"
  if [ "$grc" = 0 ]; then
    gtry "making the worktree" worktree add "$wt" "$branch"
    [ "$grc" = 0 ] || fail "the worktree $wt could not be made for issue #$issue"
  elif [ "$pushed" = yes ]; then
    gtry "fetching the branch $branch" fetch -q origin "$branch"
    [ "$grc" = 0 ] || fail "the branch $branch could not be fetched for issue #$issue"
    gtry "making the worktree" worktree add "$wt" -b "$branch" "origin/$branch"
    [ "$grc" = 0 ] || fail "the worktree $wt could not be made for issue #$issue"
  else
    gtry "making the worktree" worktree add "$wt" -b "$branch" "$ref"
    [ "$grc" = 0 ] || fail "the worktree $wt could not be made for issue #$issue"
  fi
fi
# Always run: the bump writes several files and running it twice changes nothing, so a cut in the middle of it is mended.
step "bumping the version"
sh "$wt/plugin/scripts/release/bump.sh" "$next" >/dev/null 2>&1 || fail "the version bump failed in $wt for issue #$issue"
mkdir -p "$wt/.scratch"
printf 'Releases the plugin as %s.\n\nCloses #%s\n\nSpec: specs/constitution.md\n' "$next" "$issue" > "$wt/.scratch/body.md"
gtry "adding the changes" -C "$wt" add -A
gtry "checking what is to be committed" -C "$wt" diff --cached --quiet
if [ "$grc" != 0 ]; then
  gtry "committing" -C "$wt" commit -q -m "Release the plugin as $next"
  [ "$grc" = 0 ] || fail "the commit failed in $wt for issue #$issue"
fi
gtry "pushing the branch" -C "$wt" push -q -u origin "$branch"
[ "$grc" = 0 ] || fail "the branch could not be pushed from $wt for issue #$issue"
step "opening the pull request"
pr=$(cd "$wt" && sh "${PR_OPEN:-scripts/pr-open.sh}" "Release the plugin as $next" .scratch/body.md 2>&1 | sed -n 's/^Opened pull request #\([0-9][0-9]*\).*/\1/p' | head -n 1)
[ -n "$pr" ] || fail "the pull request could not be opened from $wt for issue #$issue"
release_claim "the release is open as a pull request"
say "opened pull request #$pr for $next (issue #$issue)"
