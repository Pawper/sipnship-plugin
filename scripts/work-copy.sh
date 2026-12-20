#!/bin/sh
# A work copy for one piece of work: a new branch in its own folder, with its packages. Software makes it, so
# no agent has to remember to. The Hermes plugin runs this before it hands work to a helper.
#
#   sh work-copy.sh PROJECT_FOLDER [NAME]       make the copy; prints the new folder
#   sh work-copy.sh --bring PROJECT_FOLDER COPY bring the copy's branch into the project, by SipNShip's own git step
#
# On failure prints why to standard error and exits 1, so nothing is handed off.
# The folder is <parent>/worktrees/<project> when the project keeps one, else <parent>/handoffs.
#
# The copy is a clone from the local project, with its own git folder (its own config, hooks and branches), never a worktree
# of it: a worktree shares the project's git folder, so a helper that wrote a hook, an alias or a setting there would make the
# builder's next git command run it. Nothing in the copy reaches the project's git folder. The copy's `origin` is the
# project's own remote address, as before, so the step that sends a change on pushes from the copy; the project's own branches
# are only ever changed by --bring, which runs here with hooks and monitors off.
if [ "$1" = "--bring" ]; then
  root=$(git -C "$2" rev-parse --show-toplevel 2>/dev/null) || { echo "$2 is not in a git project" >&2; exit 1; }
  branch=$(git -C "$3" rev-parse --abbrev-ref HEAD 2>/dev/null) || { echo "$3 is not a work copy" >&2; exit 1; }
  # Not forced: a branch that already has that name in the project is never moved.
  git -C "$root" -c core.hooksPath=/dev/null -c core.fsmonitor=false fetch -q "$3" "refs/heads/$branch:refs/heads/$branch" || exit 1
  echo "$branch"
  exit 0
fi
root=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || { echo "$1 is not in a git project" >&2; exit 1; }
name=${2:-handoff-$(date +%m%d-%H%M%S)-$$}
parent=$(dirname "$root"); shared="$parent/worktrees/$(basename "$root")"
if [ -d "$shared" ]; then copy="$shared/$name"; else copy="$parent/handoffs/$name"; fi
# From the remote's main when it can be read, so an old checkout is not built on.
start=HEAD
GIT_TERMINAL_PROMPT=0 git -C "$root" fetch -q origin main >/dev/null 2>&1 && start=origin/main
said=$(git clone -q --no-checkout "$root" "$copy" 2>&1) || { printf '%s\n' "$said" >&2; exit 1; }
if [ "$start" = origin/main ]; then
  said=$(git -C "$copy" fetch -q "$root" '+refs/remotes/origin/main:refs/remotes/origin/main' 2>&1) || { printf '%s\n' "$said" >&2; exit 1; }
fi
said=$(git -C "$copy" checkout -q --no-track -b "$name" "$start" 2>&1) || { printf '%s\n' "$said" >&2; exit 1; }
# The project's own remote address (the clone's is the local folder), and the few settings a commit and a checkout need.
remote=$(git -C "$root" remote get-url origin 2>/dev/null)
if [ -n "$remote" ]; then git -C "$copy" remote set-url origin "$remote"; else git -C "$copy" remote remove origin; fi
for key in user.name user.email core.autocrlf core.eol core.longpaths core.filemode; do
  value=$(git -C "$root" config --local --get "$key" 2>/dev/null) && git -C "$copy" config "$key" "$value"
done
install() {
  if [ -f "$copy/pnpm-lock.yaml" ] && command -v pnpm >/dev/null 2>&1; then (cd "$copy" && pnpm install --frozen-lockfile --prefer-offline)
  elif [ -f "$copy/package-lock.json" ] && command -v npm >/dev/null 2>&1; then (cd "$copy" && npm ci --prefer-offline)
  fi
}
# One retry; the words are kept for whoever reads the refusal.
said=$(install 2>&1) || said=$(install 2>&1) || { printf 'installing packages in %s failed: %s\n' "$copy" "$(printf '%s' "$said" | tail -n 5)" >&2; exit 1; }
printf '%s\n' "$copy"
