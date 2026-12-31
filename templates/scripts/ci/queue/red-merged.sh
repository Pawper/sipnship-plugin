#!/bin/sh
# A change green on its own checks that goes red when the queue merges it (#7035). It was dropped with one line, tried
# again a few minutes later for ever, and nobody was asked to fix it. Now the drop leaves one note on the pull request
# for each head commit, with what failed, the error and the command that shows it, under the queue's refusal mark, so
# the drive sends a fix agent (plugin scripts/drive/refused-lib.sh). The queue leaves that head alone until the change
# or main moves: refs/queue/redmerged/PR/HEAD points at the main it was red on, so every run and machine reads it.
# Sourced by scripts/ci/merge-queue.sh; functions only. Uses red.sh's red_refs, red_ref_drop and red_heads.

# redmerged_error FILE...: the error in a failed run's output: from its first line that names a failure, at most 20
# lines, without the reporter's rules and footer; when no line names one, the last 20 lines that say anything. Pure.
redmerged_error() {
  re_esc=$(printf '\033')
  cat "$@" 2>/dev/null | tr -d '\r' | tr '\t' ' ' | sed "s/$re_esc\[[0-9;]*[A-Za-z]//g; s/<!--/< !--/g; s/~~~/---/g" | awk '
    index($0, "⎯⎯") > 0 || $0 !~ /[A-Za-z0-9]/ || $0 ~ /node_modules|node:internal/ { next }
    $0 ~ /^ *(Test Files|Tests|Start at|Duration) / { next }
    {
      line = substr($0, 1, 300)
      if (!on && line ~ /(^ *(FAIL |not ok |✖ ))|([A-Za-z]*Error[] :[])|(error TS[0-9]+)/) on = 1
      if (on && n < 20) said[++n] = line
      last[++m] = line
    }
    END {
      if (n) for (i = 1; i <= n; i++) print said[i]
      else for (i = (m > 20 ? m - 19 : 1); i <= m; i++) print last[i]
    }'
}

# redmerged_command FILE: the command the queue ran FILE with, as written from the repository root.
redmerged_command() {
  printf '%s %s\n' "${QUEUE_TEST_COMMAND:-node scripts/ci/run-test-file.mjs}" "$1"
}

# redmerged_note WHAT COMMAND HEAD ERROR WITH: the one note. Its first paragraph is the plain words a person reads;
# the error and the command follow for the fix agent; WITH names the changes merged before it, when any. Pure.
redmerged_note() {
  rn_with=""; [ -z "$5" ] || rn_with=" It was merged on top of $5, which this landing had already taken."
  printf 'The queue will not land this: %s. Its own checks are green, so it needs a fix on this branch; the queue leaves this commit alone until the change or main moves.\n\nWhat the queue saw:%s\n\n~~~\n%s\n~~~\n\nTo see it: merge main into the branch, then run `%s` from the repository root.' "$1" "$rn_with" "$4" "$2"
  case "$1" in *type-check*) ;; *) printf ' The queue runs a test file from its package folder, so a test that opens a file by a path from the root passes the change'"'"'s own checks and fails here.' ;; esac
  printf '\n\n<!-- queue-refused red-merged %s -->\n' "$3"
}

# redmerged_tell PR HEAD WHAT COMMAND FILE...: called at the drop. Records the head against the main it was red on,
# and leaves the note unless one already carries this head's mark. Never fails the batch.
redmerged_tell() {
  rt_pr=$1; rt_head=$2; rt_what=$3; rt_cmd=$4; shift 4
  [ -n "$rt_head" ] || return 0
  rt_main=$(gitb -C "$wt" rev-parse "origin/$base" 2>/dev/null)
  command -v gh_write >/dev/null 2>&1 || gh_write() { GH_TOKEN="${QUEUE_MERGE_TOKEN:-${GH_TOKEN:-}}" gh "$@"; }
  if [ -n "$rt_main" ]; then
    for rt_ref in $(red_refs redmerged | cut -f1 | grep "^refs/queue/redmerged/$rt_pr/" || true); do red_ref_drop "$rt_ref"; done
    gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/redmerged/$rt_pr/$rt_head" -f sha="$rt_main" >/dev/null 2>&1 || echo "  the drop of #$rt_pr could not be recorded, so a later run may try it again."
  fi
  if ! gh api "repos/{owner}/{repo}/issues/$rt_pr/comments?per_page=100" --jq '.[].body' 2>/dev/null </dev/null | grep -q "<!-- queue-refused [a-z-]* $rt_head -->"; then
    # The batch folder's own path is left out: the note names files as the repository does.
    rt_err=$(redmerged_error "$@" | sed "s#[^ ('\"]*$(basename "$wt")[/\\\\]##g")
    rt_with=$(printf '%s' "${carried:-}" | awk -F'\t' 'NF { printf "%s#%s", (n++ ? ", " : ""), $1 }')
    if queue_note_post "$rt_pr" "$(redmerged_note "$rt_what" "$rt_cmd" "$rt_head" "$rt_err" "$rt_with")" >/dev/null 2>&1 </dev/null; then
      echo "  a note with the error was left on #$rt_pr, for a fix agent."
    else
      echo "  the note on #$rt_pr could not be left."
    fi
  fi
  return 0
}

# redmerged_held: "NUMBER<TAB>WHY" for each open change still at a head that went red on the main there is now. One
# read when nothing is recorded. A record of an older head is dropped; a read that fails holds nothing.
redmerged_held() {
  rh_refs=$(red_refs redmerged); [ -n "$rh_refs" ] || return 0
  rh_main=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1)
  rh_heads=$(red_heads); [ -n "$rh_main" ] && [ -n "$rh_heads" ] || return 0
  rh_tab=$(printf '\t')
  printf '%s\n' "$rh_refs" | while IFS="$rh_tab" read -r rh_ref rh_sha; do
    rh_row=${rh_ref#refs/queue/redmerged/}; rh_pr=${rh_row%/*}
    if printf '%s\n' "$rh_heads" | grep -qxF "$rh_pr$rh_tab${rh_row#*/}"; then
      [ "$rh_sha" != "$rh_main" ] || printf '%s\tit went red after merging it, and is left alone until this change or main moves\n' "$rh_pr"
    else
      red_ref_drop "$rh_ref"
    fi
  done
}

# redmerged_without PICK HELD RUSH: PICK's numbers, one a line, without those HELD names; one a person asked to land
# now (RUSH) stays. Pure.
redmerged_without() {
  rw_held=" $(printf '%s\n' "$2" | cut -f1 | tr '\n' ' ') "
  for rw_n in $1; do
    case " $(printf '%s' "$3" | tr '\n' ' ') " in *" $rw_n "*) echo "$rw_n"; continue ;; esac
    case "$rw_held" in *" $rw_n "*) ;; *) echo "$rw_n" ;; esac
  done
}

# redmerged_say LINES HELD: LINES ("number<TAB>why") with each change HELD names saying why it is held. It starts
# "Could not land", so no retry time is added to it (passed.sh, passed_could_not). Pure.
redmerged_say() {
  { printf '%s\n' "$2" | awk -F'\t' 'NF >= 2 { print "H\t" $1 "\t" $2 }'; printf '%s\n' "$1" | awk -F'\t' 'NF >= 1 && $1 != "" { print "L\t" $1 "\t" $2 }'; } | awk -F'\t' '
    $1 == "H" { why[$2] = $3; next }
    { printf "%s\t%s\n", $2, ($2 in why) ? "Could not land: " why[$2] : $3 }'
}
