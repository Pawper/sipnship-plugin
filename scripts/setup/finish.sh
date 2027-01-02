#!/bin/sh
# What a project's setup does once its first pull request is merged, so the
# person is handed no command: bring the project folder up to date, add the
# build machines (the one step Windows asks the person about; where the
# computer already has a Linux beside Windows, machines there too), start the
# runner watch, make GitHub require the check on main and turn on the queue's
# self-landing, so a green change lands with no command. It says what it
# did, and is safe to run again: machines already added raise no prompt.
#
# Usage, from the project folder on main:
#   sh finish.sh --runners N      (0 for a project that builds on GitHub's machines)
# Needs gh signed in with admin on the repository; on Windows for N above 0.
runners=
branch=main
while [ $# -gt 0 ]; do
  case "$1" in
    --runners) runners=${2:-}; shift ;;
    --branch) branch=${2:-}; shift ;;
    *) echo "Unknown option $1. Usage: sh finish.sh --runners N [--branch NAME]" >&2; exit 2 ;;
  esac
  if [ $# -gt 0 ]; then shift; fi
done
case "$runners" in ''|*[!0-9]*) echo "Say how many build machines the project has: --runners N (0 for GitHub's machines)." >&2; exit 2 ;; esac

stop() { printf '%s\n' "$1"; exit 1; }
failed=0

top=$(git rev-parse --show-toplevel 2>/dev/null) || stop "This is not a project folder, so nothing was done."
cd "$top" || stop "The project folder could not be opened, so nothing was done."
at=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
[ "$at" = "$branch" ] || stop "The project folder is on $at, not $branch, so nothing was done. Run this from the main folder."

if out=$(git pull --ff-only origin "$branch" 2>&1); then
  echo "Project folder: up to date."
else
  stop "Project folder: it could not be brought up to date, so nothing else was done. $(printf '%s' "$out" | tail -n 1)"
fi

# The build machines GitHub lists, the queue's landing place left out.
machines() {
  gh api 'repos/{owner}/{repo}/actions/runners?per_page=100' \
    --jq '[.runners[] | select([.labels[].name] | (index("landing") or index("linux-landing")) | not)] | length' 2>/dev/null
}

if [ "$runners" -gt 0 ]; then
  [ -f scripts/ci/add-runner.ps1 ] || stop "Build machines: the project has no scripts/ci/add-runner.ps1, so the setup is not in this folder yet."
  ps=$(command -v powershell || command -v pwsh) || stop "Build machines: they are added on a Windows computer, and this one has no PowerShell."
  have=$(machines) || stop "Build machines: GitHub could not be read, so none were added. Check that gh is signed in with admin on the repository."
  if [ "$have" -ge "$runners" ]; then
    echo "Build machines: already added ($have), so Windows is not asked again."
  else
    echo "Build machines: Windows asks once now. Press Yes."
    here=$(cygpath -w "$top" 2>/dev/null || printf '%s' "$top")
    q=$(printf '%s' "$here" | sed "s/'/''/g")
    MSYS_NO_PATHCONV=1 "$ps" -NoProfile -ExecutionPolicy Bypass -Command "\$ErrorActionPreference = 'Stop'; Start-Process powershell -Verb RunAs -Wait -WorkingDirectory '$q' -ArgumentList '-ExecutionPolicy Bypass -File \"$q\\scripts\\ci\\add-runner.ps1\" -Count $((runners - have)) -KeepOpen'" >/dev/null 2>&1 || true
    # What GitHub lists says whether it worked; the elevated window's own words stay on screen when it did not.
    have=$(machines) || have=0
    [ "$have" -ge "$runners" ] || stop "Build machines: $have of $runners are added. Run this again and press Yes when Windows asks."
    echo "Build machines: $have added."
    # The same one yes covers the faster place for the queue's run (spec 047), where this computer already has what it
    # needs. This side is not the administrator's, as that script asks. A computer without it is told nothing.
    linux=scripts/ci/add-linux-runner.ps1
    if [ -f "$linux" ] && grep -qs 'vars.CI_LINUX_LANDING' .github/workflows/queue-drain.yml \
      && ! gh api 'repos/{owner}/{repo}/actions/runners?per_page=100' --jq '.runners[].labels[].name' 2>/dev/null | tr -d '\r' | grep -qx linux-landing \
      && "$ps" -NoProfile -ExecutionPolicy Bypass -File "$linux" -Check >/dev/null 2>&1; then
      if "$ps" -NoProfile -ExecutionPolicy Bypass -File "$linux" >/dev/null 2>&1; then
        echo "Faster place: added in the Linux this computer already has."
      else
        echo "Faster place: it could not be added, so everything runs on Windows as before."
      fi
    fi
  fi
  if "$ps" -NoProfile -ExecutionPolicy Bypass -File 'scripts/ci/runner-watch-install.ps1' >/dev/null 2>&1; then
    echo "Runner watch: started."
  else
    echo "Runner watch: it did not start. Run this again, or read what scripts/ci/runner-watch-install.ps1 says."
    failed=1
  fi
fi

if out=$(sh scripts/protect-main.sh "$branch" 2>&1); then
  echo "Required check: GitHub now requires it on $branch."
else
  case "$out" in
    *"not available for this repository"*)
      echo "Required check: GitHub does not offer this for a private repository on a free plan. The checks on each pull request still run." ;;
    *)
      echo "Required check: it could not be set. $(printf '%s' "$out" | tail -n 1)"
      failed=1 ;;
  esac
fi

# A queue with no sign-in of its own (no SipNShip connection, queue App or
# QUEUE_TOKEN) lands nothing until this variable says yes. A sign-in still
# comes first when there is one. A value already there is the person's: kept.
land=QUEUE_LAND_WITH_WORKFLOW_TOKEN
if grep -qs "$land" .github/workflows/queue-drain.yml; then
  if out=$(gh api "repos/{owner}/{repo}/actions/variables/$land" --jq .value 2>&1); then
    if [ "$out" = yes ]; then
      echo "Self-landing: already on."
    else
      echo "Self-landing: left as it was set ($land is not yes), so it was not turned on."
    fi
  else
    case "$out" in
      *"HTTP 404"*)
        if out=$(gh variable set "$land" --body yes 2>&1); then
          echo "Self-landing: turned on, so green changes land without a command."
        else
          echo "Self-landing: it could not be turned on. $(printf '%s' "$out" | tail -n 1)"
          failed=1
        fi ;;
      *)
        echo "Self-landing: GitHub could not be read, so it was not turned on. $(printf '%s' "$out" | tail -n 1)"
        failed=1 ;;
    esac
  fi
fi
exit $failed
