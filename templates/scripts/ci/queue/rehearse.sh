#!/bin/sh
# A rehearsal of the drain's slow first steps on this machine, started by hand
# (queue-drain.yml, "rehearse"): fetch every package afresh and type-check, on
# main and on main with the named open changes merged in. It takes no queue
# lock, merges nothing on GitHub and pushes nothing: everything happens in a
# copy of the checkout in a temporary folder, which goes when it ends.
#
# "place" asks the machine alone, after a landing step failed there (queue-drain.yml): main is fetched from GitHub
# afresh and its packages installed, with no change merged in and no type-check, so a red says nothing of any change.
#
# Usage: sh scripts/ci/queue/rehearse.sh main
#        sh scripts/ci/queue/rehearse.sh place        (REHEARSE_BRANCH, default main)
#        sh scripts/ci/queue/rehearse.sh "12 15"   (open changes, merged in that order)
# Needs GH_REPO and GH_TOKEN for named changes. The install and the type-check
# are the queue's own (queue/checkout.sh, queue/tc-cache.sh).
here=$(cd "$(dirname "$0")/.." && pwd)
say_fail() { echo "Rehearsal failed: $*"; exit 1; }

what=$(printf '%s' "${1:-}" | tr ',#' '  ' | tr -s ' ' | sed 's/^ //; s/ $//')
prs=""
case "$what" in
  main|place) ;;
  ''|*[!0-9\ ]*) say_fail "say \"main\", or the numbers of open changes to merge in (for example \"12 15\")." ;;
  *) prs=$what ;;
esac

. "$here/git-bounded-lib.sh"
. "$here/batch-lib.sh"
[ ! -f "$here/queue/rules-generated.sh" ] || . "$here/queue/rules-generated.sh"
. "$here/queue/checkout.sh"
. "$here/queue/tc-cache.sh"

src=$(git rev-parse --show-toplevel) || say_fail "this is not a checkout."
base_dir=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
! command -v cygpath >/dev/null 2>&1 || base_dir=$(cygpath -u "$base_dir")
tmp=$(mktemp -d "$base_dir/rehearsal.XXXXXX") || say_fail "no temporary folder could be made."
cleanup() {
  for c_pr in $prs; do git -C "$src" update-ref -d "refs/rehearsal/$c_pr" 2>/dev/null || :; done
  rm -rf "$tmp" 2>/dev/null || :
}
trap cleanup EXIT
trap 'exit 1' INT TERM
wt=$tmp/tree
flaky_dir=$tmp
main_dir=$tmp/none # no packages to link from: every one is fetched
# An empty manifest, so reading "main's" workspace members finds none instead of complaining that it is missing.
mkdir -p "$main_dir" && : > "$main_dir/package.json" || say_fail "no temporary folder could be made."

# A drain that failed may have left the checkout on a batch's branch, so the place check takes GitHub's own main.
at=HEAD
if [ "$what" = place ]; then
  gitb -C "$src" fetch -q origin "${REHEARSE_BRANCH:-main}" || say_fail "the code could not be fetched on this machine."
  at=FETCH_HEAD
fi
sha=$(git -C "$src" rev-parse "$at") || say_fail "main's commit could not be read."
git clone -q --no-checkout "$src" "$wt" && git -C "$wt" checkout -q -B rehearsal "$sha" || say_fail "the copy of main could not be made."
echo "Rehearsing on main at $(printf '%s' "$sha" | cut -c1-8), on $(hostname 2>/dev/null) ($(uname -s 2>/dev/null)). Nothing is merged on GitHub or pushed."

gen_cfg=$(cat "$wt/scripts/ci/generated-paths.txt" 2>/dev/null; echo; ! command -v landing_generated_paths >/dev/null 2>&1 || landing_generated_paths)
for pr in $prs; do
  info=$(gh api "repos/$GH_REPO/pulls/$pr" --jq '.state + " " + (.head.repo.full_name // "")' 2>/dev/null | tr -d '\r')
  [ "${info%% *}" = open ] || say_fail "#$pr is not an open change, or could not be read."
  # Its packages' install scripts run here with the packages token, so a change from another repository is never taken.
  [ "${info#* }" = "$GH_REPO" ] || say_fail "#$pr comes from another repository; a rehearsal takes only this repository's own changes."
  gitb -C "$src" fetch -q origin "+refs/pull/$pr/head:refs/rehearsal/$pr" && gitb -C "$wt" fetch -q "$src" "+refs/rehearsal/$pr:refs/rehearsal/$pr" || say_fail "#$pr could not be fetched."
  set -- -c user.name=rehearsal -c user.email=rehearsal@users.noreply.github.com
  if ! git -C "$wt" "$@" merge -q --no-ff --no-edit "refs/rehearsal/$pr" >/dev/null 2>&1; then
    clash=$(gitb -C "$wt" diff --name-only --diff-filter=U)
    git -C "$wt" merge --abort >/dev/null 2>&1 || :
    [ "$(generated_only "$clash" "$gen_cfg")" = yes ] && git -C "$wt" "$@" merge -q --no-ff --no-edit -X theirs "refs/rehearsal/$pr" >/dev/null 2>&1 \
      || say_fail "#$pr conflicts with main and the changes before it: $(printf '%s' "$clash" | tr '\n' ' ')"
    echo "  #$pr conflicted only in generated files; took its side, not rebuilt."
  fi
  echo "  merged in #$pr"
done

# Every package fetched afresh: each package manager gets an empty cache of its own.
export npm_config_cache="$tmp/cache/npm" npm_config_store_dir="$tmp/cache/pnpm" npm_config_cache_dir="$tmp/cache/pnpm-meta"
export YARN_CACHE_FOLDER="$tmp/cache/yarn" YARN_GLOBAL_FOLDER="$tmp/cache/yarn-global"
# pnpm 11 reads only its own names. One line per progress report, so the fetch can be counted; and no question before
# corepack downloads a package manager a new machine has not got.
export pnpm_config_store_dir="$tmp/cache/pnpm" pnpm_config_cache_dir="$tmp/cache/pnpm-meta"
export npm_config_reporter=append-only pnpm_config_reporter=append-only COREPACK_ENABLE_DOWNLOAD_PROMPT=0
# No GitHub sign-in reaches a package's own install scripts.
unset GH_TOKEN GITHUB_TOKEN QUEUE_PACKAGES_TOKEN

# The queue's install, saying more of why when it fails.
install_here() { # DIR HASH
  echo "Installing packages in $(basename "$1")."
  if (cd "$1" && sh -c "${QUEUE_INSTALL_COMMAND:-npm ci --no-audit --no-fund}") >"$flaky_dir/install.log" 2>&1; then
    echo "  installed"
    # Kept in files: an install may run in a subshell. pnpm names what it reused and downloaded; npm what it added.
    echo "$1" >> "$flaky_dir/installs"
    sed -n 's/.*Progress: resolved [0-9]*, reused \([0-9]*\), downloaded \([0-9]*\),.*/\1 \2/p' "$flaky_dir/install.log" | tail -n 1 >> "$flaky_dir/fetched"
    sed -n 's/^added \([0-9]*\) package.*/0 \1/p' "$flaky_dir/install.log" >> "$flaky_dir/fetched"
  else
    tail -n 30 "$flaky_dir/install.log"
    echo "$1: the install failed" >> "$flaky_dir/modules.stale"
  fi
}
ensure_modules
[ ! -s "$flaky_dir/modules.stale" ] || say_fail "the packages could not be installed on this machine."

# What shows the packages were fetched now: they came through the empty store above, and each one the project takes
# from a registry of its own (a "@scope:registry=" line in .npmrc) is in the fresh copy's node_modules.
prove_fetch() {
  [ -s "$flaky_dir/installs" ] || { echo "No packages needed installing, so none were fetched."; return 0; }
  pf_count=$(find "$wt" -path '*/node_modules/*/package.json' | grep -cE '/node_modules/(@[^/]+/)?[^/]+/package\.json$')
  [ "$pf_count" -gt 0 ] || { echo "The install named no packages, so none were fetched."; return 0; }
  [ -n "$(find "$tmp/cache" -type f 2>/dev/null | head -n 1)" ] || say_fail "nothing was written to the rehearsal's own empty store, so the packages came from somewhere else on this machine."
  pf_sum=$(awk '{ r += $1; d += $2; n++ } END { if (n) print r, d }' "$flaky_dir/fetched" 2>/dev/null)
  if [ -n "$pf_sum" ]; then
    [ "${pf_sum% *}" = 0 ] || say_fail "${pf_sum% *} package(s) were reused from a store instead of fetched."
    echo "Fetched ${pf_sum#* } package(s) into an empty store."
  else
    echo "Installed $pf_count package(s) through an empty store (this package manager names no number fetched)."
  fi
  pf_scopes=$(tr -d '\r' < "$wt/.npmrc" 2>/dev/null | sed -n 's/^\(@[A-Za-z0-9._-]*\):registry=.*/\1/p')
  pf_own=$(git -C "$wt" ls-files -- package.json '*/package.json' | while IFS= read -r pf_f; do
    sed -n 's/^[[:space:]{]*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$wt/$pf_f" | head -n 1; done)
  for pf_s in $pf_scopes; do
    for pf_n in $(git -C "$wt" ls-files -- '*pnpm-lock.yaml' '*package-lock.json' '*yarn.lock' | while IFS= read -r pf_f; do
      grep -oE "$pf_s/[A-Za-z0-9._-]+" "$wt/$pf_f"; done | sort -u); do
      ! printf '%s\n' "$pf_own" | grep -qxF "$pf_n" || continue
      [ -n "$(find "$wt" -path "*/node_modules/$pf_n/package.json" | head -n 1)" ] || say_fail "the private package $pf_n is named by the lockfile and was not installed."
      echo "  private package $pf_n was among them."
    done
  done
}
prove_fetch

[ "$what" != place ] || { echo "The place can fetch the code and install the packages."; exit 0; }

typecheck=${QUEUE_TYPECHECK_COMMAND:-}
ts_roots=$(git -C "$wt" ls-files -- tsconfig.json '*/tsconfig.json' | sed 's#/tsconfig\.json$##; s#^tsconfig\.json$#.#')
[ -n "$typecheck" ] || [ -z "$ts_roots" ] || typecheck="npx tsc --noEmit"
if [ -z "$typecheck" ]; then
  echo "This project has no type-check, so there is none to run."
else
  if ! typecheck_ok "$(git -C "$wt" ls-files)" "$wt"; then
    head -n 30 "$flaky_dir/typecheck.err"
    say_fail "the type-check went red on this machine."
  fi
  echo "The type-check passed."
fi
echo "Rehearsal passed: this machine can install the packages and type-check ${prs:+main with $(printf '#%s ' $prs | sed 's/ $//') merged in}${prs:-main}."
