#!/bin/sh
# One test shared by every hook: is the folder a project set up with the plugin?
# Sourced by hook-timed.sh and hook-node.sh, the two doors every hook in
# hooks.json goes through, so a folder that is not set up is let alone by all of them.
#
#   project_set_up DIR    succeeds when DIR, or a folder above it up to the
#                         repository root, holds a file the setup leaves; for a git
#                         worktree the main checkout is looked at too.
#
# The files: the setup (project-bootstrap, from plugin/templates/) writes
# .claude/generated-pages.txt, .claude/numbering.txt, .claude/session-brief.json
# and .claude/project-drive.json from its first release on, and .claude/rules.txt
# later; any one of them counts, so a project set up by an older version is still
# set up. None of them is a file a project that never used the plugin has.
# Only file tests and one read of a .git file: no network, no gh, no git call.
set_up_here() {
  for su_f in generated-pages.txt numbering.txt session-brief.json project-drive.json rules.txt; do
    if [ -f "$1/.claude/$su_f" ]; then return 0; fi
  done
  return 1
}

project_set_up() {
  su_start=$(printf '%s' "$1" | tr '\\' '/')
  [ -d "$su_start" ] || return 1
  # The repository root first: the nearest folder above holding .git. With none, the folder
  # itself is all there is, so a stray folder never borrows a marker from the home folder.
  su_root=$su_start; su_d=$su_start; su_n=0
  while [ "$su_n" -lt 64 ]; do
    # Git's own ceiling: a folder it names is not looked in, nor anything above it.
    case ":${GIT_CEILING_DIRECTORIES:-}:" in *":$su_d:"*) break ;; esac
    if [ -e "$su_d/.git" ]; then su_root=$su_d; break; fi
    su_p=$(dirname "$su_d")
    [ "$su_p" != "$su_d" ] || break
    su_d=$su_p; su_n=$((su_n + 1))
  done
  su_d=$su_start; su_n=0
  while [ "$su_n" -lt 64 ]; do
    set_up_here "$su_d" && return 0
    [ "$su_d" != "$su_root" ] || break
    su_d=$(dirname "$su_d"); su_n=$((su_n + 1))
  done
  if [ -f "$su_root/.git" ]; then
    # A worktree: its .git file names <main>/.git/worktrees/<name>.
    su_g=$(sed -n 's/^gitdir: *//p' "$su_root/.git" 2>/dev/null | head -n 1 | tr -d '\r' | tr '\\' '/')
    case "$su_g" in
      */.git/worktrees/*) set_up_here "${su_g%/.git/worktrees/*}" && return 0 ;;
    esac
  fi
  return 1
}

# hook_dir INPUT: the folder the session works in: the project folder the host
# names, else the working folder in the event, else where the hook runs.
hook_dir() {
  hd_d=${CLAUDE_PROJECT_DIR:-}
  if [ -z "$hd_d" ]; then
    hd_d=$(printf '%s' "$1" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 | sed 's/\\\\/\//g')
  fi
  printf '%s\n' "${hd_d:-.}"
}
