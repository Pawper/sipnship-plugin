#!/bin/sh
# A change to shared code joins the batch like any other. Sourced by
# scripts/ci/merge-queue.sh; functions only. The pure rule (shared_defer) takes
# strings; shared_rows reads git and shared_hold uses both.
#
# Shared code is the list in scripts/ci/shared-paths.txt. A change that edits
# it still reaches main in a pull request of its own (the shared-check is
# unchanged), but it no longer stops the line: the batch's one full run on the
# combination already tests what it does to the others. It waits for the next
# batch only when an earlier member of this one edits one of the same files
# (specs/009-queue-requests, "A change's slow tests run once"). With an empty
# list nothing here does anything.

# shared_defer ROWS GLOBS: ROWS is "PR<TAB>PATH" for every file of every picked
# change, the changes in landing order; GLOBS is one shell glob a line naming
# shared code. Prints, one a line, each change that edits shared code and also
# edits a file an earlier kept change edits: the ones to leave for the next
# batch. A change that edits no shared code is never left out.
shared_defer() {
  set -f
  sd_rows=$(printf '%s\n' "$1" | tr -d '\r' | tr '\\' '/' | while IFS="$(printf '\t')" read -r sd_pr sd_p; do
    [ -n "$sd_pr" ] || continue
    sd_hit=no
    for sd_pat in $(printf '%s\n' "$2" | tr -d '\r' | sed 's/#.*//' | sed '/^[ \t]*$/d'); do
      case "$sd_p" in $sd_pat) sd_hit=yes; break ;; esac
    done
    printf '%s\t%s\t%s\n' "$sd_pr" "$sd_p" "$sd_hit"
  done)
  set +f
  printf '%s\n' "$sd_rows" | awk -F'\t' '
    NF >= 3 { if (!($1 in ord)) { ord[$1] = ++n; order[n] = $1 }; files[$1] = files[$1] "\n" $2; if ($3 == "yes") shared[$1] = 1 }
    END {
      for (i = 1; i <= n; i++) {
        pr = order[i]; hit = 0
        if (shared[pr]) {
          m = split(files[pr], F, "\n")
          for (j = 2; j <= m; j++) if (F[j] in owner) { hit = 1; break }
        }
        if (hit) { print pr; continue }
        m = split(files[pr], F, "\n")
        for (j = 2; j <= m; j++) if (!(F[j] in owner)) owner[F[j]] = pr
      }
    }'
}

# shared_rows PICK: "PR<TAB>PATH" for each file each picked change edits, read
# from git the way lone_rows reads them (the heads fetched as refs/queue/pr-N).
# Nothing when main cannot be fetched.
shared_rows() {
  fetch_base >/dev/null 2>&1 || return 0
  for sr_pr in $1; do
    sr_head=$(fetch_pr_head "$sr_pr" 2>/dev/null) || continue
    sr_mb=$(gitb merge-base "origin/$base" "$sr_head" 2>/dev/null) || continue
    gitb diff --name-only "$sr_mb" "$sr_head" 2>/dev/null | tr -d '\r' | while IFS= read -r sr_p; do
      [ -z "$sr_p" ] || printf '%s\t%s\n' "$sr_pr" "$sr_p"
    done
  done
}

# shared_hold_said PR: the line a change left for the next batch carries.
shared_hold_said() {
  printf '#%s not tried: it edits shared code that another change in this batch also edits, so it waits for the next batch.\n' "$1"
}

# shared_hold PICK: the changes of PICK to leave for the next batch, one a
# line, and nothing when the project lists no shared code or fewer than two
# changes are picked.
shared_hold() {
  sh_globs=$(cat "${here:-.}/shared-paths.txt" 2>/dev/null | tr -d '\r' | sed 's/#.*//' | sed '/^[ \t]*$/d')
  [ -n "$sh_globs" ] || return 0
  [ "$(printf '%s\n' $1 | grep -c .)" -ge 2 ] || return 0
  shared_defer "$(shared_rows "$1")" "$sh_globs"
}
