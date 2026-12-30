#!/bin/sh
# What a queue run landed, named in its closing line (#6912). Sourced by scripts/ci/merge-queue.sh; functions only.

# landed_mark PR: this run landed PR. landed_say: the run's closing words naming every one, "landed #1 #2" or "landed nothing".
landed_mark() { printf '%s\n' "$1" >> "$flaky_dir/landed.run" 2>/dev/null || true; }
landed_say() {
  ls_list=$(sort -n -u "$flaky_dir/landed.run" 2>/dev/null | sed '/^$/d' | sed 's/^/#/' | tr '\n' ' ' | sed 's/ $//')
  if [ -n "$ls_list" ]; then printf 'landed %s' "$ls_list"; else printf 'landed nothing'; fi
}
