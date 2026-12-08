#!/bin/sh
# A work copy for one piece of work: a new branch in its own folder, with its packages. Software makes it, so
# no agent has to remember to. The Hermes plugin runs this before it hands work to a helper.
#
#   sh work-copy.sh PROJECT_FOLDER [NAME]
#
# Prints the new folder. On failure prints why to standard error and exits 1, so nothing is handed off.
# The folder is <parent>/worktrees/<project> when the project keeps one, else <parent>/handoffs.
root=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || { echo "$1 is not in a git project" >&2; exit 1; }
name=${2:-handoff-$(date +%m%d-%H%M%S)-$$}
parent=$(dirname "$root"); shared="$parent/worktrees/$(basename "$root")"
if [ -d "$shared" ]; then copy="$shared/$name"; else copy="$parent/handoffs/$name"; fi
# From the remote's main when it can be read, so an old checkout is not built on.
start=HEAD
GIT_TERMINAL_PROMPT=0 git -C "$root" fetch -q origin main >/dev/null 2>&1 && start=origin/main
said=$(git -C "$root" worktree add -q --no-track -b "$name" "$copy" "$start" 2>&1) || { printf '%s\n' "$said" >&2; exit 1; }
install() {
  if [ -f "$copy/pnpm-lock.yaml" ] && command -v pnpm >/dev/null 2>&1; then (cd "$copy" && pnpm install --frozen-lockfile --prefer-offline)
  elif [ -f "$copy/package-lock.json" ] && command -v npm >/dev/null 2>&1; then (cd "$copy" && npm ci --prefer-offline)
  fi
}
# One retry; the words are kept for whoever reads the refusal.
said=$(install 2>&1) || said=$(install 2>&1) || { printf 'installing packages in %s failed: %s\n' "$copy" "$(printf '%s' "$said" | tail -n 5)" >&2; exit 1; }
printf '%s\n' "$copy"
