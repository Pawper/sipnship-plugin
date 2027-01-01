#!/bin/sh
# Makes the worktree one agent works in, before the agent starts (#7237): on a new branch that does not follow the
# default branch, with its own install. Agents that shared the main checkout switched branches under each other and
# one pushed from it.
#
# Usage, from the project root:
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/unit-worktree.sh" ISSUE [WORDS]          a new unit's branch, issue-ISSUE-WORDS
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/unit-worktree.sh" ISSUE --branch BRANCH  an open change's own branch
#
# Prints "worktree: PATH", "branch: NAME" and "install: done|none|failed in DIR", or ends 1 with "held: WHY".
# The folder is the one worktree-access.sh probes (worktrees_dir_pick), so the check before a round and the folder an
# agent gets are never two different places. A tick woken on a runner runs as the runner's own account, which may not
# reach the folder the project's instructions name: the brief gives the path printed here instead.
here=$(dirname "$0")
. "$here/../../hooks/scripts/lib.sh"
. "$here/worktree-access-lib.sh"
. "$here/../../templates/scripts/ci/git-bounded-lib.sh"

usage() { echo "usage: unit-worktree.sh ISSUE [WORDS] | ISSUE --branch BRANCH" >&2; exit 2; }
held() { echo "held: $1"; exit 1; }

issue=${1:-}
case "$issue" in ''|*[!0-9]*) usage ;; esac
branch=""; words=""
if [ "${2:-}" = --branch ]; then branch=${3:-}; [ -n "$branch" ] || usage; else words=${2:-}; fi

main=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git/*$##')
[ -n "$main" ] || held "this folder is not a git repository"
conf=""
[ ! -f "$main/.claude/project-drive.json" ] || conf=$(json_field "$(cat "$main/.claude/project-drive.json")" worktreesDir)
listed=$(git -C "$main" worktree list --porcelain 2>/dev/null | tr -d '\r')
dir=$(worktrees_dir_pick "$conf" "$listed" "$main")
case "$dir" in /*|?:*) ;; *) dir=$main/$dir ;; esac

def=$(git -C "$main" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null); def=${def#origin/}; def=${def:-main}
gitb -C "$main" fetch -q origin >/dev/null 2>&1 || echo "note: origin could not be fetched, so this starts from what was last fetched" >&2

if [ -z "$branch" ]; then
  slug=$(printf '%s' "$words" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9' '-' | sed 's/--*/-/g; s/^-//' | cut -c 1-40 | sed 's/-$//')
  branch=issue-$issue${slug:+-$slug}
fi
[ "$branch" != "$def" ] || held "$def is the default branch, and no agent works on it"

# The folder: the branch's own name, or the next free one. One already holding this branch is used again.
name=$(printf '%s' "$branch" | tr '/' '-')
path=$dir/$name; n=1; reuse=no
while [ -e "$path" ]; do
  if [ "$(git -C "$path" symbolic-ref -q --short HEAD 2>/dev/null)" = "$branch" ] && [ -f "$path/.git" ]; then reuse=yes; break; fi
  n=$((n + 1)); path=$dir/$name-$n
done

if [ "$reuse" = no ]; then
  mkdir -p "$dir" 2>/dev/null || held "the worktrees folder $dir cannot be written by this account"
  if git -C "$main" rev-parse -q --verify "refs/heads/$branch" >/dev/null 2>&1; then
    force=""
    ! printf '%s\n' "$listed" | grep -qx "branch refs/heads/$branch" || force=--force
    said=$(git -C "$main" worktree add -q $force "$path" "$branch" 2>&1) || held "git could not make the worktree $path: $(printf '%s' "$said" | tail -n 1)"
    # A local branch behind the pushed one is brought up from inside its own worktree.
    ! git -C "$path" rev-parse -q --verify "refs/remotes/origin/$branch" >/dev/null 2>&1 || git -C "$path" merge -q --ff-only "origin/$branch" >/dev/null 2>&1 || true
  else
    from=origin/$def
    ! git -C "$main" rev-parse -q --verify "refs/remotes/origin/$branch" >/dev/null 2>&1 || from=origin/$branch
    said=$(git -C "$main" worktree add -q --no-track -b "$branch" "$path" "$from" 2>&1) || held "git could not make the worktree $path: $(printf '%s' "$said" | tail -n 1)"
  fi
fi

# Its own install, in every folder with a lockfile, never a link to another checkout's packages.
installed=none; log=$path/.scratch/install.log
locks=$(git -C "$path" ls-files -- pnpm-lock.yaml '*/pnpm-lock.yaml' package-lock.json '*/package-lock.json' yarn.lock '*/yarn.lock' 2>/dev/null | grep -vE '(^|/)(node_modules|fixtures|templates|test|tests)/')
while IFS= read -r lock; do
  [ -n "$lock" ] || continue
  case "$lock" in */*) at=${lock%/*} ;; *) at=. ;; esac
  case "${lock##*/}" in
    pnpm-lock.yaml) if command -v pnpm >/dev/null 2>&1; then run="pnpm install --frozen-lockfile"; else run="corepack pnpm install --frozen-lockfile"; fi ;;
    yarn.lock) run="yarn install --frozen-lockfile" ;;
    *) run="npm ci --no-audit --no-fund" ;;
  esac
  mkdir -p "$path/.scratch"
  if (cd "$path/$at" && $run) >>"$log" 2>&1 </dev/null; then
    case "$installed" in none) installed=done ;; esac
  else
    installed="failed in $at; the agent installs it before its first test (see .scratch/install.log)"
  fi
done <<EOF
$locks
EOF

echo "worktree: $path"
echo "branch: $branch"
echo "install: $installed"
