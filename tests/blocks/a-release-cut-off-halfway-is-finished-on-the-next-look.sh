# A release whose preparation was cut off (the drive's wake check cancelled after the issue was filed, or a step failed) is
# finished on the next look under the same issue: an open release issue with no pull request is not "open", only a pull
# request is. One look finishes it at a time (the issue is claimed), and an issue a person has in progress is left alone.
# Every case is a throwaway repository with a bare origin; the issue, the pull request and the claim are stand-ins, and the
# script itself is never run for real.
section 'a release cut off halfway is finished on the next look'
# The public release is read from this block's own stand-in, whatever an earlier block of the part left set.
unset PLUGIN_PUBLISHED_TAGS PLUGIN_PUBLISHING
# Slow, and kept (#5632): issue, pull request and claim are stand-ins, and only this proves a half-made release is finished, once.

# cut_new: a fresh repository (Maya's rooftop garden, one plugin change past its release) and its stand-ins, in $cut.
cut_new() {
  cut=$(mktemp -d); cut_gh="$cut/bin"; mkdir -p "$cut_gh" "$cut/origin.git" "$cut/claims"
  printf '#!/bin/sh\ncase "$*" in *tags*) echo plugin-v0.43.54 ;; *) exit 1 ;; esac\n' > "$cut_gh/gh"; chmod +x "$cut_gh/gh"
  git init -q --bare "$cut/origin.git"
  git init -q -b main "$cut/maya-garden"
  (
    cd "$cut/maya-garden" && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p plugin/.claude-plugin plugin/scripts/release
    printf '{\n  "name": "sipnship",\n  "version": "0.43.54"\n}\n' > plugin/.claude-plugin/plugin.json
    cat > plugin/scripts/release/bump.sh <<'EOF'
#!/bin/sh
cd "$(dirname "$0")/../../.." || exit 1
sed "s/\"version\": \"[^\"]*\"/\"version\": \"$1\"/" plugin/.claude-plugin/plugin.json > plugin/.claude-plugin/plugin.json.new && cat plugin/.claude-plugin/plugin.json.new > plugin/.claude-plugin/plugin.json && mv plugin/.claude-plugin/plugin.json.new plugin/.claude-plugin/plugin.json.aside
[ -z "$BUMP_STOP_AFTER_FIRST" ] || exit 0
sed "s/\"version\": \"[^\"]*\"/\"version\": \"$1\"/" plugin/package.json > plugin/package.json.new && cat plugin/package.json.new > plugin/package.json && mv plugin/package.json.new plugin/package.json.aside
EOF
    printf '{\n  "name": "sipnship",\n  "version": "0.43.54"\n}\n' > plugin/package.json
    printf '.scratch/\n*.aside\n' > .gitignore
    git add -A && git commit -q -m "Release the plugin as 0.43.54" && printf 'a\n' > plugin/watering.txt && git add -A && git commit -q -m "A plugin change" && git remote add origin "$cut/origin.git" && git push -q origin main
  ) >/dev/null 2>&1
  printf '#!/bin/sh\necho x >> "%s/issues-filed.txt"\necho "Filed issue #501: https://example.test/501"\n' "$cut" > "$cut/issue-open.sh"
  printf '#!/bin/sh\ncat .scratch/body.md > "%s/body-seen.txt"\necho x >> "%s/pulls-opened.txt"\nprintf "502\\tRelease the plugin as 0.43.55\\n" >> "%s/pulls.txt"\necho "Opened pull request #502: https://example.test/502"\n' "$cut" "$cut" "$cut" > "$cut/pr-open.sh"
  # The claim: a file per issue stands in for the claim comment, which GitHub numbers in the order it received them. A file made
  # with noclobber (an exclusive create) and not a folder: two looks at the same moment must not both win, and `mkdir` of an
  # existing folder was seen to succeed in that race (Ubuntu's own mkdir, about four times in ten). Not a link either: `ln -s`
  # needs a right a busy or differently set up Windows machine may not give, and then every claim in the block fails (#4813).
  cat > "$cut/claim.sh" <<'EOF'
#!/bin/sh
f="$CUT/claims/$1"
echo "$(date +%s.%N) pid $$ $2 $1" >> "$CUT/claim.log"
case "$2" in
  claim) if (set -C; : > "$f") 2>/dev/null; then echo "claimed tok$1"; else echo "taken: another look holds it"; exit 1; fi ;;
  release) mv "$f" "$f.released.$$" 2>/dev/null; echo released ;;
esac
EOF
  : > "$cut/issues.txt"; : > "$cut/pulls.txt"; : > "$cut/closed.txt"
}
cut_run() { (cd "$cut/maya-garden" && CUT=$cut PREPARE_CLOSED="$cut/closed.txt" PATH="$cut_gh:$PATH" PREPARE_ISSUES="$cut/issues.txt" PREPARE_PULLS="$cut/pulls.txt" ISSUE_OPEN="$cut/issue-open.sh" PR_OPEN="$cut/pr-open.sh" PREPARE_CLAIM="$cut/claim.sh" PREPARE_WORKTREES="$cut/worktrees" sh "${CUT_PREPARE:-$root/scripts/release/prepare.sh}" "$@" 2>>"$cut/steps.txt"); }
cut_run_with() { (cd "$cut/maya-garden" && CUT=$cut PREPARE_CLOSED="$cut/closed.txt" PATH="$cut_gh:$PATH" PREPARE_ISSUES="$cut/issues.txt" PREPARE_PULLS="$cut/pulls.txt" ISSUE_OPEN="$cut/issue-open.sh" PR_OPEN="$cut/pr-open.sh" PREPARE_CLAIM="$1" PREPARE_WORKTREES="$cut/worktrees" sh "${CUT_PREPARE:-$root/scripts/release/prepare.sh}" 2>>"$cut/steps.txt"); }
cut_count() { if [ -f "$1" ]; then grep -c . "$1"; else echo 0; fi; }
cut_wt() { printf '%s\n' "$cut/worktrees/release-0-43-55"; }
cut_origin_version() { git -C "$cut/origin.git" show release-0-43-55:plugin/.claude-plugin/plugin.json 2>/dev/null | sed -n 's/.*"version": "\(.*\)".*/\1/p'; }
OPENED="release: opened pull request #502 for 0.43.55 (issue #600)"
HAND='600\tRelease the plugin as 0.43.55\n'

# Cut after the issue: no worktree, no branch, no pull request. The next look finishes it under the same issue.
cut_new; printf "$HAND" > "$cut/issues.txt"
eq "an open release issue with no branch and no pull request is finished under the same issue" "$OPENED" "$(cut_run)"
eq "no second issue was filed, the branch carries the bump and the pull request closes the issue" "0 0.43.55 1" "$(cut_count "$cut/issues-filed.txt") $(cut_origin_version) $(grep -c '^Closes #600$' "$cut/body-seen.txt")"
eq "its claim is released when it is done" "yes" "$(ls "$cut/claims" | grep -q released && echo yes || echo no)"

# Cut after the worktree: the worktree and branch are there, nothing else.
cut_new; printf "$HAND" > "$cut/issues.txt"
(cd "$cut/maya-garden" && mkdir -p "$cut/worktrees" && git worktree add -q "$(cut_wt)" -b release-0-43-55 origin/main) >/dev/null 2>&1
eq "a worktree and branch made by an earlier try are carried on" "$OPENED" "$(cut_run)"
eq "the carried-on branch holds the bump, pushed" "0.43.55" "$(cut_origin_version)"

# Cut after the bump: the bump is in the worktree, not committed.
cut_new; printf "$HAND" > "$cut/issues.txt"
(cd "$cut/maya-garden" && mkdir -p "$cut/worktrees" && git worktree add -q "$(cut_wt)" -b release-0-43-55 origin/main && sh "$(cut_wt)/plugin/scripts/release/bump.sh" 0.43.55) >/dev/null 2>&1
eq "a bump not yet committed is committed, pushed and opened" "$OPENED" "$(cut_run)"
eq "and the branch carries it" "0.43.55 1" "$(cut_origin_version) $(git -C "$(cut_wt)" log --oneline origin/main..HEAD | grep -c .)"

# Cut after the commit: committed here, never pushed.
cut_new; printf "$HAND" > "$cut/issues.txt"
(cd "$cut/maya-garden" && mkdir -p "$cut/worktrees" && git worktree add -q "$(cut_wt)" -b release-0-43-55 origin/main && sh "$(cut_wt)/plugin/scripts/release/bump.sh" 0.43.55 && git -C "$(cut_wt)" add -A && git -C "$(cut_wt)" commit -q -m "Release the plugin as 0.43.55") >/dev/null 2>&1
eq "a commit never pushed is pushed and opened, with no second commit" "$OPENED 1" "$(cut_run) $(git -C "$(cut_wt)" log --oneline origin/main..HEAD | grep -c .)"

# Cut after the push: the branch is on the remote, there is no pull request.
cut_new; printf "$HAND" > "$cut/issues.txt"
(cd "$cut/maya-garden" && mkdir -p "$cut/worktrees" && git worktree add -q "$(cut_wt)" -b release-0-43-55 origin/main && sh "$(cut_wt)/plugin/scripts/release/bump.sh" 0.43.55 && git -C "$(cut_wt)" add -A && git -C "$(cut_wt)" commit -q -m "Release the plugin as 0.43.55" && git -C "$(cut_wt)" push -q -u origin release-0-43-55) >/dev/null 2>&1
eq "a branch pushed with no pull request gets its pull request, under the same issue" "$OPENED 0 1" "$(cut_run) $(cut_count "$cut/issues-filed.txt") $(cut_count "$cut/pulls-opened.txt")"
# The same, from a clone that never had the branch: another computer pushed it, and it is fetched and carried on.
cut_new; printf "$HAND" > "$cut/issues.txt"
(git clone -q "$cut/origin.git" "$cut/other" && cd "$cut/other" && git config user.email t@t && git config user.name t && git checkout -q -b release-0-43-55 && sh plugin/scripts/release/bump.sh 0.43.55 && git add -A && git commit -q -m "Release the plugin as 0.43.55" && git push -q origin release-0-43-55) >/dev/null 2>&1
eq "a branch that is only on the remote is fetched and its pull request opened" "$OPENED 1" "$(cut_run) $(cut_count "$cut/pulls-opened.txt")"

# Cut in the middle of the bump: the first file holds the number, the others do not. The bump is run again, so all agree.
cut_new; printf "$HAND" > "$cut/issues.txt"
(cd "$cut/maya-garden" && mkdir -p "$cut/worktrees" && git worktree add -q "$(cut_wt)" -b release-0-43-55 origin/main && BUMP_STOP_AFTER_FIRST=1 sh "$(cut_wt)/plugin/scripts/release/bump.sh" 0.43.55 && git -C "$(cut_wt)" add -A && git -C "$(cut_wt)" commit -q -m "Release the plugin as 0.43.55" && git -C "$(cut_wt)" push -q -u origin release-0-43-55) >/dev/null 2>&1
eq "a cut after the first file of the bump is mended: every file holds the number" "$OPENED 0.43.55" "$(cut_run) $(git -C "$cut/origin.git" show release-0-43-55:plugin/package.json | sed -n 's/.*"version": "\(.*\)".*/\1/p')"

# A pull request a person closed without merging is not opened again.
cut_new; printf "$HAND" > "$cut/issues.txt"; printf '2151\trelease-0-43-55\n' > "$cut/closed.txt"
(cd "$cut/maya-garden" && mkdir -p "$cut/worktrees" && git worktree add -q "$(cut_wt)" -b release-0-43-55 origin/main && sh "$(cut_wt)/plugin/scripts/release/bump.sh" 0.43.55 && git -C "$(cut_wt)" add -A && git -C "$(cut_wt)" commit -q -m "Release the plugin as 0.43.55" && git -C "$(cut_wt)" push -q -u origin release-0-43-55) >/dev/null 2>&1
eq "a release closed by hand is left alone, and none is opened" "release: 0.43.55 was closed by hand (#2151), so it is left alone 0" "$(cut_run) $(cut_count "$cut/pulls-opened.txt")"
eq "and a dry run says so too" "release: 0.43.55 was closed by hand (#2151), so it is left alone" "$(cut_run --dry-run)"

# Half-made leftovers.
cut_new; printf "$HAND" > "$cut/issues.txt"
mkdir -p "$cut/worktrees/release-0-43-55"; printf 'half\n' > "$cut/worktrees/release-0-43-55/half-made.txt"
eq "a folder in the way that is no worktree is moved aside, and the release is made" "$OPENED yes" "$(cut_run) $([ -f "$cut/worktrees/release-0-43-55.aside-1/half-made.txt" ] && echo yes || echo no)"
cut_new; printf "$HAND" > "$cut/issues.txt"
(cd "$cut/maya-garden" && git branch release-0-43-55 origin/main) >/dev/null 2>&1
eq "a branch of an earlier try with no worktree gets one and is carried on" "$OPENED" "$(cut_run)"

# A release that is really open is left alone: a pull request, with or without its issue.
cut_new; printf "$HAND" > "$cut/issues.txt"; printf '700\tRelease the plugin as 0.43.55\n' > "$cut/pulls.txt"
eq "a release with a pull request is named and nothing is made" "release: 0.43.55 is already open (#700) no no" "$(cut_run) $([ -d "$cut/worktrees" ] && echo yes || echo no) $([ -d "$cut/claims/600" ] && echo yes || echo no)"

# Two looks at once: one claims first, the other leaves it alone.
cut_new; printf "$HAND" > "$cut/issues.txt"; mkdir "$cut/claims/600"
eq "a try still running (the issue is claimed) is left alone" "release: 0.43.55 is already open (#600, another look is finishing it) no" "$(cut_run) $([ -d "$cut/worktrees" ] && echo yes || echo no)"
cut_new; printf "$HAND" > "$cut/issues.txt"
(cut_run > "$cut/look-1.txt") & cp_1=$!
(cut_run > "$cut/look-2.txt") & cp_2=$!
wait "$cp_1" "$cp_2"
eq "two looks at the same moment: one finishes it, the other leaves it alone, and one pull request is opened" "1 1 1" "$(cat "$cut/look-1.txt" "$cut/look-2.txt" | grep -c 'opened pull request') $(cat "$cut/look-1.txt" "$cut/look-2.txt" | grep -c 'is already open') $(cut_count "$cut/pulls-opened.txt")"

# What each of the two looks said, for the failing case to show.
cut_said() { printf 'first look:  %s\nsecond look: %s\nclaims:\n%s\npulls: %s\n' "$(cat "$1" 2>/dev/null)" "$(cat "$2" 2>/dev/null)" "$(cat "$cut/claim.log" 2>/dev/null)" "$(cat "$cut/pulls.txt" 2>/dev/null)"; }
[ "$(cat "$cut/look-1.txt" "$cut/look-2.txt" | grep -c 'is already open')" = 1 ] || cut_said "$cut/look-1.txt" "$cut/look-2.txt"

# The same, with the order forced every time: the second look reads the lists, is held before its claim, and the first look
# finishes the release and gives the claim back in that gap. The second then takes the claim, reads again, and finds the pull request.
cut_new; printf "$HAND" > "$cut/issues.txt"
cat > "$cut/hold.sh" <<'EOF'
: > "$CUT/held"
n=0
while [ ! -f "$CUT/go" ] && [ "$n" -lt 600 ]; do sleep 0.1; n=$((n + 1)); done
EOF
(export PREPARE_HOLD="$cut/hold.sh"; cut_run > "$cut/second-look.txt") & cp_h=$!
cut_n=0
while [ ! -f "$cut/held" ] && [ "$cut_n" -lt 600 ]; do sleep 0.1; cut_n=$((cut_n + 1)); done
cut_run > "$cut/first-look.txt"
: > "$cut/go"
wait "$cp_h"
eq "a look held between its read and its claim, while another finishes the release, reads again and finds it open" "$OPENED|release: 0.43.55 is already open (#502)|1" "$(cat "$cut/first-look.txt")|$(cat "$cut/second-look.txt")|$(cut_count "$cut/pulls-opened.txt")"
eq "and it gave its claim back" "yes" "$(ls "$cut/claims" | grep -c released | awk '{ print ($1 >= 2) ? "yes" : "no" }')"

# An issue a person has in progress is not taken over.
cut_new; printf '600\tRelease the plugin as 0.43.55\tin-progress\n' > "$cut/issues.txt"
eq "an issue a person filed by hand and has in progress is left alone" "release: 0.43.55 is already open (#600, someone is working on it) no" "$(cut_run) $([ -d "$cut/worktrees" ] && echo yes || echo no)"
eq "and a dry run says it is open too" "release: 0.43.55 is already open (#600, someone is working on it)" "$(cut_run --dry-run)"
cut_new; printf "$HAND" > "$cut/issues.txt"
eq "a dry run of a cut release says it would finish it" "release: would finish 0.43.55 under issue #600" "$(cut_run --dry-run)"

# A try that fails leaves the release free for the next look.
cut_new; printf "$HAND" > "$cut/issues.txt"; git -C "$cut/maya-garden" remote set-url origin "$cut/nowhere.git"
eq "a push that fails is said, and the claim is released" "yes" "$(cut_run | grep -q 'could not prepare 0.43.55 (the branch could not be pushed' && ls "$cut/claims" | grep -q released && echo yes || echo no)"
git -C "$cut/maya-garden" remote set-url origin "$cut/origin.git"
eq "the next look finishes what the failed one left" "$OPENED" "$(cut_run)"

# With nothing open at all the issue is filed, as before.
cut_new
eq "with no release open the issue is filed, the bump made and the pull request opened" "release: opened pull request #502 for 0.43.55 (issue #501)" "$(cut_run)"

# One line per step on stderr as it starts, in order, and nothing but the one result line on stdout.
cut_new; printf "$HAND" > "$cut/issues.txt"
cut_out=$(cut_run)
eq "a clean look prints one result line on stdout" "$OPENED" "$cut_out"
eq "and one line per step on stderr, in order" "$(printf '%s\n' \
  'release step: looking for the branch release-0-43-55 on origin' 'release step: tidying the worktree list' 'release step: fetching main' \
  'release step: listing the worktrees' 'release step: looking for the branch release-0-43-55 here' 'release step: making the worktree' \
  'release step: bumping the version' 'release step: adding the changes' 'release step: checking what is to be committed' \
  'release step: committing' 'release step: pushing the branch' 'release step: opening the pull request')" "$(cat "$cut/steps.txt")"

# A git that never answers, for each bounded step: the look ends inside its bound with the step named, gives its claim back, and the
# next look carries on from where it stopped. The stand-in stalls for the one call named in CUT_STALL (the words of the call, flags
# left out, begin with it); every other call is the real git. No test measures time. The bound (PREPARE_GIT_SECONDS) applies to every
# git call of the look, the real ones too, so a bound of one second beside a busy machine ends a real call before the stalled one
# (#5618: "a push that never answers" named the step before it). The first call of the look has no real call before it, so it is the
# one case that stalls for real, under a bound of one second. The others are given a bound no real call comes near, and the stand-in
# ends the way a bound ends a call (CUT_STALL_RC, the status 124 timeout gives), so each waits on the event it tests, never on a bound.
cut_real_git=$(command -v git)
cut_stall_new() {
  mkdir -p "$cut/gitshim"
  cat > "$cut/gitshim/git" <<'EOF2'
#!/bin/sh
words=; skip=no
for a in "$@"; do
  if [ "$skip" = yes ]; then skip=no; continue; fi
  case "$a" in -C) skip=yes ;; -*) ;; *) words="$words${words:+ }$a" ;; esac
done
case "$words" in "$CUT_STALL"*) [ -z "$CUT_STALL" ] || { [ -z "$CUT_STALL_RC" ] || exit "$CUT_STALL_RC"; exec sleep 30; } ;; esac
[ -z "$CUT_SLOW" ] || sleep "$CUT_SLOW"
exec "$CUT_REAL_GIT" "$@"
EOF2
  chmod +x "$cut/gitshim/git"
}
# $1 the call that stalls, $2 its bound in seconds ("1": it stalls for real and the bound ends it; more: the stand-in ends it as a bound does),
# $3 a pause before every real call (a busy machine), the default none.
cut_stalled() { (export CUT_STALL="$1" CUT_REAL_GIT="$cut_real_git" PREPARE_GIT_SECONDS="${2:-1}" CUT_SLOW="${3:-}"; [ "${2:-1}" = 1 ] || export CUT_STALL_RC=124; PATH="$cut/gitshim:$PATH"; cut_run); }
cut_stall_case() {
  # $1 the call that stalls, $2 what the line names, $3 " (issue #600)" once the issue is known, $4 the bound
  cut_new; printf "$HAND" > "$cut/issues.txt"; cut_stall_new
  eq "a $1 that never answers ends the look with the step named" "release: could not prepare 0.43.55 ($2 timed out after ${4:-300}s$3)" "$(cut_stalled "$1" "${4:-300}")"
  eq "and the next look carries on from there" "$OPENED" "$(cut_run)"
}
cut_stall_case "ls-remote" "looking for the branch release-0-43-55 on origin" "" 1
cut_stall_case "worktree prune" "tidying the worktree list" " (issue #600)"
cut_stall_case "fetch origin main" "fetching main" " (issue #600)"
cut_stall_case "worktree list" "listing the worktrees" " (issue #600)"
cut_stall_case "rev-parse" "looking for the branch release-0-43-55 here" " (issue #600)"
cut_stall_case "worktree add" "making the worktree" " (issue #600)"
cut_stall_case "add" "adding the changes" " (issue #600)"
cut_stall_case "diff" "checking what is to be committed" " (issue #600)"
cut_stall_case "commit" "committing" " (issue #600)"
cut_stall_case "push" "pushing the branch" " (issue #600)"
# A busy machine: every real call is late (the stand-in waits before it), by more than the one second the first case's bound allows. The
# stalled call is still the one named, and the real ones before it are not.
cut_new; printf "$HAND" > "$cut/issues.txt"; cut_stall_new
eq "with every real git call late, a call that never answers is still the step named, not the one before it" "release: could not prepare 0.43.55 (tidying the worktree list timed out after 300s (issue #600))" "$(cut_stalled "worktree prune" 300 2)"
eq "and the next look carries on from there, as before" "$OPENED" "$(cut_run)"
# Fetching a branch that is only on origin.
cut_new; printf "$HAND" > "$cut/issues.txt"; cut_stall_new
(git clone -q "$cut/origin.git" "$cut/other" && cd "$cut/other" && git config user.email t@t && git config user.name t && git checkout -q -b release-0-43-55 && sh plugin/scripts/release/bump.sh 0.43.55 && git add -A && git commit -q -m "Release the plugin as 0.43.55" && git push -q origin release-0-43-55) >/dev/null 2>&1
eq "a fetch of the branch that never answers ends the look with the step named" "release: could not prepare 0.43.55 (fetching the branch release-0-43-55 timed out after 300s (issue #600))" "$(cut_stalled "fetch origin release-0-43-55" 300)"
eq "and the next look carries on from there" "$OPENED" "$(cut_run)"

# The whole of it has a budget: with none left no git call is started, and the next look carries on.
cut_new; printf "$HAND" > "$cut/issues.txt"
eq "a look with its time spent starts no git call and says so" "release: could not prepare 0.43.55 (ran out of time before looking for the branch release-0-43-55 on origin)" "$(PREPARE_TOTAL_SECONDS=0 cut_run)"
eq "and the next look carries on" "$OPENED" "$(cut_run)"

# Where the bounded git file is missing the script still works, git as it was. A copy of the plugin's scripts, without it.
cut_new; printf "$HAND" > "$cut/issues.txt"
mkdir -p "$cut/copy/templates/scripts/ci"
cp -r "$root/hooks" "$root/scripts" "$cut/copy/" 2>/dev/null; cp -r "$root/.claude-plugin" "$cut/copy/" 2>/dev/null
cp "$root/templates/scripts/ci/"*.sh "$cut/copy/templates/scripts/ci/" 2>/dev/null; mv "$cut/copy/templates/scripts/ci/git-bounded-lib.sh" "$cut/git-bounded-lib.sh.aside"
eq "without the bounded git file a look still finishes the release" "$OPENED" "$(CUT_PREPARE="$cut/copy/scripts/release/prepare.sh" cut_run)"

# A claim that failed for a reason of its own is not "another look is finishing it" (#4813): the line says what failed, and the next look,
# whose claim works, finishes the release. Stand-in claims: one that fails with an error, one that says nothing, one that is slow, and one held by
# someone else, which still says another look has it.
cut_new; printf "$HAND" > "$cut/issues.txt"
printf '#!/bin/sh\necho "taken: the claim could not be posted"\nexit 1\n' > "$cut/claim-fails.sh"
eq "a claim that could not be posted says so, not that another look has it" "release: 0.43.55 is open (#600), but its claim could not be taken (taken: the claim could not be posted); the next look tries again" "$(cut_run_with "$cut/claim-fails.sh")"
printf '#!/bin/sh
echo "taken: gh is not available, so the claim cannot be checked"
exit 1
' > "$cut/claim-nogh.sh"
eq "a claim that cannot be checked says so, not that another look has it" "release: 0.43.55 is open (#600), but its claim could not be taken (taken: gh is not available, so the claim cannot be checked); the next look tries again" "$(cut_run_with "$cut/claim-nogh.sh")"
eq "and it made nothing: no issue, no pull request" "0 0" "$(cut_count "$cut/issues-filed.txt") $(cut_count "$cut/pulls-opened.txt")"
eq "the next look, whose claim works, finishes it under the same issue" "$OPENED" "$(cut_run)"
cut_new; printf "$HAND" > "$cut/issues.txt"
printf '#!/bin/sh\nexit 1\n' > "$cut/claim-silent.sh"
eq "a claim that fails with no word says it gave no answer" "release: 0.43.55 is open (#600), but its claim could not be taken (no answer from the claim); the next look tries again" "$(cut_run_with "$cut/claim-silent.sh")"
printf '#!/bin/sh\necho "taken: the issue could not be read"\nexit 1\n' > "$cut/claim-unread.sh"
eq "a claim that could not read the issue says that" "release: 0.43.55 is open (#600), but its claim could not be taken (taken: the issue could not be read); the next look tries again" "$(cut_run_with "$cut/claim-unread.sh")"
printf '#!/bin/sh\necho "taken: another starter claimed it (tok9)"\nexit 1\n' > "$cut/claim-held.sh"
held_claim="$cut/claim-held.sh"
eq "a claim another starter holds still says another look is finishing it" "release: 0.43.55 is already open (#600, another look is finishing it)" "$(cut_run_with "$held_claim")"
printf '#!/bin/sh\nsleep 3\necho "claimed tok600"\n' > "$cut/claim-slow.sh" # waits-on-clock-ok: the stand-in only answers late; nothing here is set against a number of seconds
eq "a claim that takes seconds to answer is waited for, and the release is finished" "$OPENED" "$(cut_run_with "$cut/claim-slow.sh")"
# The stand-in claim needs no right to make links: with `ln` failing, the block's own claim still works.
cut_new; printf "$HAND" > "$cut/issues.txt"; mkdir -p "$cut/nolink"; printf '#!/bin/sh\nexit 1\n' > "$cut/nolink/ln"; chmod +x "$cut/nolink/ln"
eq "the stand-in claim works where links cannot be made" "$OPENED" "$(PATH="$cut/nolink:$PATH" cut_run)"
# #4861: a claim that has held the release for a look or two with nothing pushed and no pull request is no one's work: it is given
# back and the release goes on; a fresh one, or one with a branch pushed, is left alone, and one whose age is not known too.
cut_new; printf "$HAND" > "$cut/issues.txt"
printf '#!/bin/sh\ncase "$2" in\n claim) if [ -f "$CUT/freed" ]; then echo "claimed tok600"; else echo "taken: another starter claimed it (old-1)"; exit 1; fi ;;\n holder) printf "old-1\\t3600\\n" ;;\n release) [ -f "$CUT/freed" ] || echo "$3" > "$CUT/freed"; echo released ;;\nesac\n' > "$cut/claim-stale.sh"
stale_claim="$cut/claim-stale.sh"
eq "a claim held an hour with nothing pushed is given back and the release is finished" "$OPENED old-1" "$(cut_run_with "$stale_claim") $(cat "$cut/freed" 2>/dev/null)"
cut_new; printf "$HAND" > "$cut/issues.txt"
printf '#!/bin/sh\ncase "$2" in\n claim) echo "taken: another starter claimed it (new-1)"; exit 1 ;;\n holder) printf "new-1\\t60\\n" ;;\n release) echo "$3" > "$CUT/freed"; echo released ;;\nesac\n' > "$cut/claim-fresh.sh"
fresh_claim="$cut/claim-fresh.sh"
eq "a claim held a minute is left alone" "release: 0.43.55 is already open (#600, another look is finishing it) no" "$(cut_run_with "$fresh_claim") $([ -f "$cut/freed" ] && echo yes || echo no)"
eq "a claim whose age cannot be read is left alone" "release: 0.43.55 is already open (#600, another look is finishing it)" "$(cut_run_with "$held_claim")"
cut_new; printf "$HAND" > "$cut/issues.txt"
(cd "$cut/maya-garden" && mkdir -p "$cut/worktrees" && git worktree add -q "$(cut_wt)" -b release-0-43-55 origin/main && sh "$(cut_wt)/plugin/scripts/release/bump.sh" 0.43.55 && git -C "$(cut_wt)" add -A && git -C "$(cut_wt)" commit -q -m "Release the plugin as 0.43.55" && git -C "$(cut_wt)" push -q -u origin release-0-43-55) >/dev/null 2>&1
eq "a fresh claim on a release whose branch is pushed is left alone" "release: 0.43.55 is already open (#600, another look is finishing it) no" "$(cut_run_with "$fresh_claim") $([ -f "$cut/freed" ] && echo yes || echo no)"
eq "an old claim on a branch left with no pull request is given back, and the look opens it" "$OPENED old-1" "$(cut_run_with "$stale_claim") $(cat "$cut/freed" 2>/dev/null)"

# A second issue for the same version is never filed, and a leftover copy is closed (#5556).
cut_new; printf '#!/bin/sh\necho "$1 kept $2" >> "%s/closes.txt"\n' "$cut" > "$cut/close.sh"
printf '600\tRelease the plugin as 0.43.55\n601\tRelease the plugin as 0.43.55\n' > "$cut/issues.txt"
eq "two open issues for one version: the first is finished and the copy is closed by the script" "$OPENED 601 kept 600 0" "$(PREPARE_CLOSE="$cut/close.sh" cut_run) $(cat "$cut/closes.txt") $(cut_count "$cut/issues-filed.txt")"
# A release that just landed (its issue closed with it) is not filed again, also when its tag is not out yet.
cut_new; printf '600\tRelease the plugin as 0.43.55\n' > "$cut/landed.txt"
eq "a release issue closed just now means no second issue is filed" "release: 0.43.55 is already finished (#600 landed just now) 0" "$(PREPARE_LANDED="$cut/landed.txt" cut_run) $(cut_count "$cut/issues-filed.txt")"

# A look cut after filing the issue leaves one issue for the version, and the next look finishes under it.
# cut_filing: an issue-open stand-in whose issue is listed from then on, and which notes the key it was filed under.
cut_filing() {
  printf '#!/bin/sh\necho x >> "%s/issues-filed.txt"\necho "$ISSUE_OPEN_KEY" > "%s/key-seen.txt"\nprintf "600\\tRelease the plugin as 0.43.55\\n" >> "%s/issues.txt"\n[ ! -f "%s/answer-lost" ] || exit 1\necho "Filed issue #600: https://example.test/600"\n' "$cut" "$cut" "$cut" "$cut" > "$cut/issue-open.sh"
}
# Cut while filing: the issue is there, the answer never came back.
cut_new; cut_filing; : > "$cut/answer-lost"
eq "a look that lost the answer to its filing says so, and filed it under the version's key" "release: could not prepare 0.43.55 (the issue could not be filed: ) release-0.43.55" "$(cut_run) $(cat "$cut/key-seen.txt")"
eq "the next look finishes under that issue, and no second one is filed" "$OPENED 1" "$(cut_run) $(cut_count "$cut/issues-filed.txt")"
# Cut after filing and claiming: the look is ended outright, as a bound ends it, and its claim is left behind.
cut_new; cut_filing
cat > "$cut/claim-cut.sh" <<'EOF'
#!/bin/sh
f="$CUT/claims/$1"
case "$2" in
  claim)
    (set -C; echo "$3" > "$f") 2>/dev/null || { echo "taken: another starter claimed it"; exit 1; }
    if [ ! -f "$CUT/was-cut" ]; then : > "$CUT/was-cut"; kill -9 "$(awk 'END { print $3 }' .scratch/drive/release-claims.txt)"; exit 1; fi
    echo "claimed $3" ;;
  holder) [ ! -f "$f" ] || printf '%s\t5\n' "$(cat "$f")" ;;
  release) mv "$f" "$f.released.$$"; echo released ;;
esac
EOF
cut_first=$(cut_run_with "$cut/claim-cut.sh")
eq "a look cut after filing and claiming says nothing and leaves its claim" " yes" "$cut_first $([ -f "$cut/claims/600" ] && echo yes || echo no)"
eq "the very next look gives that claim back and finishes under the same issue" "$OPENED 1" "$(cut_run_with "$cut/claim-cut.sh") $(cut_count "$cut/issues-filed.txt")"
# A claim whose look is still running is left alone.
cut_new; printf "$HAND" > "$cut/issues.txt"; mkdir -p "$cut/maya-garden/.scratch/drive"
printf '600 live-1 %s\n' "$$" > "$cut/maya-garden/.scratch/drive/release-claims.txt"; echo live-1 > "$cut/claims/600"
eq "a claim whose look is still running is left alone" "release: 0.43.55 is already open (#600, another look is finishing it) yes" "$(cut_run_with "$cut/claim-cut.sh") $([ -f "$cut/claims/600" ] && echo yes || echo no)"
# The open issues cannot be read: nothing is filed, since one may be open already.
cut_new
cut_unread() { (cd "$cut/maya-garden" && CUT=$cut PATH="$cut_gh:$PATH" PREPARE_ISSUES= ISSUE_OPEN="$cut/issue-open.sh" PREPARE_CLAIM="$cut/claim.sh" PREPARE_WORKTREES="$cut/worktrees" sh "$root/scripts/release/prepare.sh" 2>>"$cut/steps.txt"); }
eq "with the open issues unreadable nothing is filed" "release: could not prepare 0.43.55 (the open issues could not be read) 0" "$(cut_unread) $(cut_count "$cut/issues-filed.txt")"

# One preparation for a version, wherever each runs (#5969). PREPARE_HOLD stands in for the moment before the filing, which
# another preparation can fill.
TAKEN="release: 0.43.55 is already open (#600, another preparation has it)"
cut_new; printf 'printf "600\\tRelease the plugin as 0.43.55\\n" >> "$CUT/issues.txt"\n' > "$cut/rival.sh"
eq "an issue filed by another preparation while this one counted is seen, and nothing is filed" "$TAKEN 0" "$(export PREPARE_HOLD="$cut/rival.sh"; cut_run) $(cut_count "$cut/issues-filed.txt")"
# Both file at the same moment: the lower number has it and the later one closes its own copy.
cut_new; printf '#!/bin/sh\necho "$1 kept $2" >> "%s/closes.txt"\n' "$cut" > "$cut/close.sh"
printf '#!/bin/sh\nprintf "601\\tRelease the plugin as 0.43.55\\n600\\tRelease the plugin as 0.43.55\\n" >> "%s/issues.txt"\necho "Filed issue #601: https://example.test/601"\n' "$cut" > "$cut/issue-open.sh"
eq "a copy filed at the same moment is closed by the look that filed it, which stands down" "$TAKEN 601 kept 600 no" "$(PREPARE_CLOSE="$cut/close.sh" cut_run) $(cat "$cut/closes.txt") $([ -d "$cut/worktrees" ] && echo yes || echo no)"

# The other preparation pushes the branch while this one works: the refused push is not a failure.
cut_new; printf "$HAND" > "$cut/issues.txt"; rm -f "$cut/issues.txt"; : > "$cut/issues.txt"
cat > "$cut/push.sh" <<'EOF'
(git clone -q "$CUT/origin.git" "$CUT/other" && cd "$CUT/other" && git config user.email o@o && git config user.name o && git checkout -q -b release-0-43-55 && sh plugin/scripts/release/bump.sh 0.43.55 && git add -A && git commit -q -m "Release the plugin as 0.43.55, elsewhere" && git push -q origin release-0-43-55) >/dev/null 2>&1
EOF
eq "a push refused because the branch already holds the version is read as another preparation having it" "release: 0.43.55 is already open (#501, another preparation has it) 0 yes" "$(export PREPARE_HOLD="$cut/push.sh"; cut_run) $(cut_count "$cut/pulls-opened.txt") $(ls "$cut/claims" | grep -q released && echo yes || echo no)"
printf '501\tRelease the plugin as 0.43.55\n' > "$cut/issues.txt"
eq "the next look gives the branch left with no pull request its pull request" "release: opened pull request #502 for 0.43.55 (issue #501) 1" "$(cut_run) $(cut_count "$cut/pulls-opened.txt")"

# The other preparation opened the pull request first.
cut_new; printf "$HAND" > "$cut/issues.txt"
printf '#!/bin/sh\nprintf "700\\tRelease the plugin as 0.43.55\\n" >> "%s/pulls.txt"\necho "A pull request for release-0-43-55 already exists:"\n' "$cut" > "$cut/pr-open.sh"
eq "a pull request opened meanwhile is named, not reported as a failure" "release: 0.43.55 is already open (#700)" "$(cut_run)"

# Posted with the builder's own sign-in, a note comes before the number and the list read earlier does not hold it.
cut_new; printf "$HAND" > "$cut/issues.txt"
printf '#!/bin/sh\necho "The service could not open this pull request, so it is opened with your own sign-in instead." >&2\nprintf "note without a line end "\necho "Opened pull request #703: https://example.test/703"\n' > "$cut/pr-open.sh"
eq "a pull request posted with the builder's own sign-in is said to be opened" "release: opened pull request #703 for 0.43.55 (issue #600)" "$(cut_run)"
# One that shows in the list only on the second read is found by it, not reported as a failure.
cut_new; printf "$HAND" > "$cut/issues.txt"
printf '#!/bin/sh\necho "no number here"\n' > "$cut/pr-open.sh"
# The list gets its line when the script waits between its two reads, so no clock decides which read finds it.
printf '#!/bin/sh\nprintf "704\\tRelease the plugin as 0.43.55\\n" >> "%s/pulls.txt"\n' "$cut" > "$cut_gh/sleep"; chmod +x "$cut_gh/sleep"
eq "a pull request that shows late is read afresh and named" "release: 0.43.55 is already open (#704)" "$(cut_run)"

# A count that cannot be trusted files nothing: it reaches back past the last releases looked at.
cut_new
(cd "$cut/maya-garden" && sed 's/0\.43\.54/0.43.55/' plugin/.claude-plugin/plugin.json > p.aside && cat p.aside > plugin/.claude-plugin/plugin.json && git commit -q -am "Release the plugin as 0.43.55" && git push -q origin main) >/dev/null 2>&1
eq "a count reaching back past the releases looked at files nothing" "release: could not prepare 0.43.56 (the count of unreleased changes cannot be trusted: 1 changes reaches back past the last 1 releases) 0" "$(PREPARE_RELEASES_BACK=1 cut_run) $(cut_count "$cut/issues-filed.txt")"
# A shallow copy gets the rest of its history before it counts.
cut_new
git clone -q --depth 1 "file://$(cd "$cut/origin.git" && { pwd -W 2>/dev/null || pwd; })" "$cut/shallow" >/dev/null 2>&1
(cd "$cut/shallow" && git config user.email t@t && git config user.name t && git config core.autocrlf false)
mv "$cut/maya-garden" "$cut/full.aside"; mv "$cut/shallow" "$cut/maya-garden"
eq "a shallow copy fetches its history first, and then counts and files" "true release: opened pull request #502 for 0.43.55 (issue #501) false" "$(git -C "$cut/maya-garden" rev-parse --is-shallow-repository) $(cut_run) $(git -C "$cut/maya-garden" rev-parse --is-shallow-repository)"

# Leftover issues of releases that already landed (one issue per version): older or equal versions are closed, a person's is not.
cut_new; printf '#!/bin/sh\necho "$1 $2" >> "%s/closes.txt"\n' "$cut" > "$cut/close.sh"
printf '600\tRelease the plugin as 0.43.55\n590\tRelease the plugin as 0.43.54\n580\tRelease the plugin as 0.43.50\n570\tRelease the plugin as 0.43.49\tin-progress\n' > "$cut/issues.txt"
eq "a landed release closes any other open issue for its version or an older one, never one in progress or the next" "$OPENED 580 landed-0.43.54 590 landed-0.43.54" "$(PREPARE_CLOSE="$cut/close.sh" cut_run) $(sort "$cut/closes.txt" | tr '\n' ' ' | sed 's/ $//')"
