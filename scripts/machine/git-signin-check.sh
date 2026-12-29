#!/bin/sh
# Git over https can open a sign-in window on the desktop and wait for a
# person who is not there, for ever, taking the command that asked (and the
# agent, look or script that ran it) with it. This is the one place that
# knows how to keep that from happening.
#
#   sh git-signin-check.sh env      lines `export NAME=value` that turn git's and its helper's prompting off
#   sh git-signin-check.sh count    how many sign-in helpers are running on this computer (a number)
#   sh git-signin-check.sh line     one plain sentence when any are, nothing when none are
#   sh git-signin-check.sh setup    make git use the GitHub command line's sign-in for github.com (this user)
#   sh git-signin-check.sh check    prove it: a git command with no sign-in available returns within seconds
# Every part fails soft; `check` exits 1 only when git waited.

# The switches: git's own, and the credential manager's.
signin_env() {
  printf '%s\n' 'export GIT_TERMINAL_PROMPT=0' 'export GCM_INTERACTIVE=never'
}

signin_count() {
  n=0
  if command -v tasklist >/dev/null 2>&1; then
    n=$(tasklist //NH 2>/dev/null | tr -d '\r' | grep -ci '^git-credential-manager')
  elif command -v pgrep >/dev/null 2>&1; then
    n=$(pgrep -fc 'git-credential-manager' 2>/dev/null)
  fi
  printf '%s\n' "${n:-0}"
}

signin_line() {
  n=$(signin_count)
  case "$n" in ''|*[!0-9]*) return 0 ;; esac
  [ "$n" -gt 0 ] || return 0
  if [ "$n" -eq 1 ]; then
    printf '%s\n' "1 git command is waiting for a sign-in window on this computer. Nothing will answer it; it is ended on its own within minutes."
  else
    printf '%s\n' "$n git commands are waiting for a sign-in window on this computer. Nothing will answer them; they are ended on their own within minutes."
  fi
}

# Git asks the GitHub command line for github.com's sign-in, which the
# builder already gave. The first empty value clears the installer's helper
# for that address only, so it is never asked.
signin_setup() {
  command -v git >/dev/null 2>&1 || return 0
  command -v gh >/dev/null 2>&1 || return 0
  git config --global --replace-all credential.https://github.com.helper '' 2>/dev/null || return 0
  git config --global --add credential.https://github.com.helper '!gh auth git-credential' 2>/dev/null || true
}

# A fresh home with no saved sign-in, prompting off: a repository that needs
# one must fail at once. Returns 0 when git came back in time.
signin_check() {
  command -v git >/dev/null 2>&1 || return 0
  d=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null) || return 0
  start=$(date +%s)
  run=""
  command -v timeout >/dev/null 2>&1 && run="timeout -k 2 15"
  GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never HOME=$d USERPROFILE=$d XDG_CONFIG_HOME=$d GIT_CONFIG_NOSYSTEM=1 \
    $run git ls-remote https://github.com/sipnship-no-such-owner/no-such-repo.git >/dev/null 2>&1
  rc=$?
  secs=$(( $(date +%s) - start ))
  rm -rf "$d"
  if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] || [ "$secs" -gt 10 ]; then
    printf '%s\n' "git waited ${secs} seconds with no sign-in available: prompting is not off."
    return 1
  fi
  printf '%s\n' "git returned in ${secs} seconds with no sign-in available."
}

case "${1:-}" in
  env) signin_env ;;
  count) signin_count ;;
  line) signin_line ;;
  setup) signin_setup ;;
  check) signin_check ;;
  '') : ;;
  *) printf 'usage: git-signin-check.sh env|count|line|setup|check\n' >&2; exit 2 ;;
esac
