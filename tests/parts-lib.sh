#!/bin/sh
# The suite's blocks, its parts and stopping at the first red.
# Sourced by tests/run.sh; pure apart from printing.
#
# A block starts with a line  section 'NAME'  at the start of a line. The
# lines before the first block are the prelude, kept in every part; the
# lines from "# --- end of blocks" on are the summary, kept in every part.
#
# Which part a block belongs to lives in one data file, tests/parts.txt: a
# line is  PART NAME  (the part, a space, the block's name exactly as its
# section line gives it, quotes unescaped). A block the file does not name
# runs in no part, and a test of the suite fails it.

parts_file() { printf '%s\n' "${PARTS_FILE:-$root/tests/parts.txt}"; }

# parts_data: the assignment file, comments and blank lines dropped.
parts_data() { tr -d '\r' < "$(parts_file)" | grep -v '^[ 	]*\(#\|$\)'; }

# part_names: the parts CI runs side by side, in the file's order.
part_names() { parts_data | awk '{ if (!($1 in s)) { s[$1] = 1; print $1 } }'; }

# The suite is split one file a block: run.sh keeps the prelude, then one line
#   . "$root/tests/blocks/FILE.sh"
# a block, in order, then the summary; each file starts at its block's section
# line (comment lines right above it come with it). tests/split-suite.mjs makes
# the split. Everything below reads the suite as one script, the files put
# back in their places, which is the one file the suite was before the split.

# suite_list_expand RUN_SH: RUN_SH as it is, except that the line sourcing tests/blocks.list (the block files, one
# source line each, in order: a list that joins line by line, so two changes that each add a block never clash in
# run.sh) is replaced by the list's own lines, read beside RUN_SH. A run.sh with no such line is printed as it is.
suite_list_expand() {
  awk -v d="$(dirname "$1")" '
    /^\. "\$root\/tests\/blocks\.list"$/ {
      f = d "/blocks.list"; n = 0
      while ((getline l < f) > 0) { print l; n++ }
      close(f)
      if (!n) { printf "the suite lists no block file: %s\n", f > "/dev/stderr"; bad = 1 }
      next
    }
    { print }
    END { exit bad }' "$1"
}

# suite_text RUN_SH: the whole suite as one script, each block line replaced
# by its file (read beside RUN_SH). A run.sh that sources no block file is
# printed as it is. Fails, naming the file, when a listed file is missing.
suite_text() {
  suite_list_expand "$1" | awk -v d="$(dirname "$1")" '
    /^\. "\$root\/tests\/blocks\/[^"\/]+\.sh"$/ {
      f = $0; sub(/^\. "\$root\/tests\//, "", f); sub(/"$/, "", f); f = d "/" f; n = 0
      while ((getline l < f) > 0) { print l; n++ }
      close(f)
      if (!n) { printf "the suite lists a block file that is missing or empty: %s\n", f > "/dev/stderr"; bad = 1 }
      next
    }
    { print }
    END { exit bad }'
}

# suite_text_at REV TOP: the whole suite as one script as it was at commit REV
# of the repository at TOP (the plugin folder is plugin/ there).
suite_text_at() {
  git -C "$2" show "$1:plugin/tests/run.sh" 2>/dev/null | awk -v rev="$1" -v top="$2" '
    /^\. "\$root\/tests\/blocks\.list"$/ { c = "git -C \"" top "\" show \"" rev ":plugin/tests/blocks.list\""; while ((c | getline l) > 0) print l; close(c); next }
    { print }' | awk -v rev="$1" -v top="$2" '
    /^\. "\$root\/tests\/blocks\/[^"\/]+\.sh"$/ {
      f = $0; sub(/^\. "\$root\/tests\//, "", f); sub(/"$/, "", f)
      c = "git -C \"" top "\" show \"" rev ":plugin/tests/" f "\""
      while ((c | getline l) > 0) print l
      close(c); next
    }
    { print }'
}

# block_file_name FILE: the name of the block a block file holds (its first
# section line), or nothing.
block_file_name() {
  [ -f "$1" ] || return 0
  suite_blocks < "$1" | head -n 1
}

# suite_blocks < run.sh: the name of every block, one per line.
suite_blocks() {
  awk '/^section '\''/ {
    name = $0; sub(/^section '\''/, "", name); sub(/'\''$/, "", name)
    gsub(/'\''"'\''"'\''/, "'\''", name); print name }'
}

# part_of NAME: the part a block belongs to; nothing when it is unassigned.
part_of() {
  parts_data | awk -v b="$1" '{ n = $0; sub(/^[^ ]+ /, "", n); if (n == b) { print $1; exit } }'
}

# part_script PART < run.sh: the script with only that part's blocks; with
# SUITE_BLOCKS set (the names a change runs, one a line, from tests/block-files.mjs
# select), only those of them.
part_script() {
  PARTS_DATA=$(parts_data) awk -v part="$1" '
    BEGIN {
      n = split(ENVIRON["PARTS_DATA"], q, "\n")
      for (i = 1; i <= n; i++) {
        name = q[i]; sub(/^[^ ]+ /, "", name)
        of[name] = substr(q[i], 1, length(q[i]) - length(name) - 1)
      }
      if ("SUITE_BLOCKS" in ENVIRON) {
        only = 1; m = split(ENVIRON["SUITE_BLOCKS"], w, "\n")
        for (i = 1; i <= m; i++) want[w[i]] = 1
      }
      keep = 1; dealt = ("SUITE_DEALT_PART" in ENVIRON && "SUITE_BLOCKS" in ENVIRON) ? ENVIRON["SUITE_DEALT_PART"] : ""
    }
    /^# --- end of blocks/ { keep = 1 }
    /^section '\''/ {
      name = $0; sub(/^section '\''/, "", name); sub(/'\''$/, "", name)
      gsub(/'\''"'\''"'\''/, "'\''", name)
      # Dealt over fewer jobs (SUITE_DEALT_PART): the first part of a job runs every chosen block dealt to it, from
      # whatever part; its other parts run none.
      if (dealt != "") keep = ((name in of) && part == dealt && (name in want))
      else keep = ((name in of) && of[name] == part && (!only || (name in want)))
    }
    keep { print; next }
    /^(\. "\$root\/(scripts|hooks|templates)\/[^"]*"(; )?)+$/ { print }'
}

# block_script NAME < run.sh: the script with only the one block called NAME
# (the prelude and the summary stay). Every block passes alone (#2500), so
# what a block needs is loaded for it: the libraries the other blocks source
# (a line made only of sources under scripts, hooks or templates) are sourced here too, in
# order, never left to the block before it.
block_script() {
  awk -v want="$1" '
    BEGIN { keep = 1 }
    /^# --- end of blocks/ { keep = 1 }
    /^section '\''/ {
      name = $0; sub(/^section '\''/, "", name); sub(/'\''$/, "", name)
      gsub(/'\''"'\''"'\''/, "'\''", name)
      keep = (name == want)
    }
    keep { print; next }
    /^(\. "\$root\/(scripts|hooks|templates)\/[^"]*"(; )?)+$/ { print }'
}

# parts_touching FILE... < suite: the parts with a block that names any of
# the files (a path under plugin/ is looked for without that prefix, as
# the suite writes it), one per line, in the parts file's order. A block's
# own file (tests/blocks/*.sh) selects that block's part.
parts_touching() {
  pt_script=$(cat)
  for pt_part in $(part_names); do
    for pt_file in "$@"; do
      pt_rel=${pt_file#plugin/}; pt_rel=${pt_rel#./}
      # The console's own files are run whole by the one console block.
      case "$pt_rel" in console/*) [ "$pt_part" = console ] && { printf '%s\n' console; break; } ;; esac
      case "$pt_rel" in tests/blocks/*.sh)
        pt_name=$(block_file_name "${root:-.}/$pt_rel")
        if [ -n "$pt_name" ] && [ "$(part_of "$pt_name")" = "$pt_part" ]; then printf '%s\n' "$pt_part"; break; fi ;;
      esac
      if printf '%s\n' "$pt_script" | part_script "$pt_part" | grep -qF -- "$pt_rel"; then
        printf '%s\n' "$pt_part"; break
      fi
    done
  done
}

# block_failed TEXT: record a failure's lines against the current block.
block_failed() {
  block_fails="${block_fails:+$block_fails
}$1"
}

# stop_if_red: with --fail-fast, end at the first block that failed,
# naming it and its failing lines.
stop_if_red() {
  [ "$fail_fast" = yes ] && [ -n "$block_fails" ] || return 0
  printf '\nStopped at the first failing block: %s\n%s\n' "$block" "$block_fails"
  printf '\n%s passed, %s failed (stopped early)\n' "$pass" "$fail"
  exit 1
}

# block_limit NAME LIMITS: the seconds block NAME may take. LIMITS is the
# text of tests/block-limits.txt, "SECONDS NAME" a line; a block it does
# not name gets 60.
block_limit() {
  printf '%s\n' "$2" | tr -d '\r' | awk -v b="$1" '
    /^[ \t]*(#|$)/ { next }
    { n = $1; sub(/^[ \t]*[0-9]+[ \t]+/, ""); if ($0 == b) { print n; found = 1; exit } }
    END { if (!found) print 60 }'
}

# console_crash_only LOG: yes when a node test run's TAP log (the owner
# console block's own run) failed only because a test file crashed the
# process outright — Windows' STATUS_ACCESS_VIOLATION and kin, reported as
# the whole file with no assertion of its own (`code: 'ERR_TEST_FAILURE'`,
# never `'ERR_ASSERTION'`) — and never when a real assertion failed too.
# The crash moves between files under load and is rare alone, so the block
# retries the whole run once on this shape before it fails (#2897).
console_crash_only() {
  if grep -q "code: 'ERR_ASSERTION'" "$1"; then echo no
  elif grep -q "code: 'ERR_TEST_FAILURE'" "$1"; then echo yes
  else echo no
  fi
}

# block_pid: the process number a fresh subshell gets, read by a builtin from
# the shell's own record, so the call is one fork and no exec. Processes are
# numbered one after another, so the difference between two readings is how many
# the block started (a shell start is a fork and an exec: what the machine
# can start in a second bounds the suite, not its processors). Nothing when the
# record cannot be read, and nothing on Windows: it hands process and thread
# ids from one table, in steps, so the difference there is no count (#6069).
block_pid() { case "${OSTYPE:-}" in msys*|cygwin*) return 0 ;; esac; ( read -r bp_x _ < /proc/self/stat 2>/dev/null && printf '%s\n' "$bp_x" ); }

# block_starts BEFORE AFTER: how many processes started between two readings
# (not counting the reading itself); nothing for readings that do not fit.
block_starts() {
  case "$1$2" in ''|*[!0-9]*) return 0 ;; esac
  [ "$2" -gt "$1" ] || return 0
  printf '%s\n' $(( $2 - $1 - 1 ))
}

# block_end: print the block that just ended and its seconds, and warn
# when it took longer than its limit. It never fails the run: a check
# passes or fails on whether the work is right, and time is a metric.
block_end() {
  [ -n "$block" ] && [ -n "$block_start" ] || return 0
  be_s=$(( $(date +%s) - block_start ))
  be_l=$(block_limit "$block" "$(cat "$root/tests/block-limits.txt" 2>/dev/null)")
  printf 'time  %s: %ss (limit %ss)\n' "$block" "$be_s" "$be_l"
  be_p=$(block_starts "${block_pid0:-}" "$(block_pid)")
  [ -z "$be_p" ] || printf 'starts  %s: %s processes\n' "$block" "$be_p"
  if [ "$be_s" -gt "$be_l" ]; then
    printf 'WARN  the block "%s" took %ss, over its limit of %ss (it passes; time is watched on Cost, never gated)\n' "$block" "$be_s" "$be_l"
    [ -n "$GITHUB_ACTIONS" ] && printf '::warning title=A slow test block::"%s" took %ss, over its limit of %ss\n' "$block" "$be_s" "$be_l"
  fi
  block_count=$(( ${block_count:-0} + 1 ))
  if [ "$be_s" -gt 120 ]; then
    printf 'slow  %s: %ss (over two minutes)\n' "$block" "$be_s"
    slow_blocks="${slow_blocks:+$slow_blocks, }$block ($be_s s)"
  fi
  block_start=
}

# section NAME: start a block.
section() {
  block_end
  stop_if_red
  block=$1
  block_fails=
  block_start=$(date +%s)
  block_pid0=$(block_pid)
  printf '\n# %s\n' "$1"
}
