#!/bin/sh
# A rehearsal of the drain's slow first steps on this machine, started by hand
# (queue-drain.yml, "rehearse"): fetch every package afresh and type-check, on
# main and on main with the named open changes merged in. It takes no queue
# lock, merges nothing on GitHub and pushes nothing: everything happens in a
# copy of the checkout in a temporary folder, which goes when it ends.
#
# Usage: sh scripts/ci/queue/rehearse.sh main
#        sh scripts/ci/queue/rehearse.sh "12 15"   (open changes, merged in that order)
# Needs GH_REPO and GH_TOKEN for named changes. The install and the type-check
# are the queue's own (queue/checkout.sh, queue/tc-cache.sh).
here=$(cd "$(dirname "$0")/.." && pwd)
say_fail() { echo "Rehearsal failed: $*"; exit 1; }

what=$(printf '%s' "${1:-}" | tr ',#' '  ' | tr -s ' ' | sed 's/^ //; s/ $//')
prs=""
case "$what" in
  main) ;;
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

sha=$(git -C "$src" rev-parse HEAD) || say_fail "main's commit could not be read."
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
# No GitHub sign-in reaches a package's own install scripts.
unset GH_TOKEN GITHUB_TOKEN QUEUE_PACKAGES_TOKEN

# The queue's install, saying more of why when it fails.
install_here() { # DIR HASH
  echo "Installing packages in $(basename "$1")."
  if (cd "$1" && sh -c "${QUEUE_INSTALL_COMMAND:-npm ci --no-audit --no-fund}") >"$flaky_dir/install.log" 2>&1; then
    echo "  installed"
  else
    tail -n 30 "$flaky_dir/install.log"
    echo "$1: the install failed" >> "$flaky_dir/modules.stale"
  fi
}
ensure_modules
[ ! -s "$flaky_dir/modules.stale" ] || say_fail "the packages could not be installed on this machine."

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
