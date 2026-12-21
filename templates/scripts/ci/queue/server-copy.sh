#!/bin/sh
# The plugin ships a built copy of the server, made from the packages' source (scripts/mcp/generate.mjs) and checked
# in. Each change rebuilds it on its own branch, so two changes put together, or one on a main that has moved, leave
# a copy that matches neither: the batch went red with no change at fault (#5247). The batch makes it once, from its
# merged tree, as it does the template lists. Only the plugin's home has the generator; elsewhere this does nothing.
# A change landing alone has the same done on its own branch (serial_server_copy, #5252). Sourced by
# merge-queue.sh; functions only.

# server_copy_refresh DIR BASE: in the checkout at DIR, after its last merge, build the copy and commit it when it
# differs; say which, and how long it took. Always returns 0: a copy that cannot be made never stops a batch, since a
# build broken on one machine would then stop every batch that changes a package. The batch goes on with the copy it
# has, and the copy's own test says if that is stale.
server_copy_refresh() {
  sc_out=plugin/console/mcp-server.generated.js
  [ -f "$1/scripts/mcp/generate.mjs" ] && [ -f "$1/$sc_out" ] || return 0
  sc_began=$(date +%s); sc_rc=0
  sc_err=$( (cd "$1" && node scripts/mcp/generate.mjs) 2>&1) || sc_rc=$?
  sc_took="$(( $(date +%s) - sc_began ))s"
  if [ "$sc_rc" -eq 0 ]; then
    if gitb -C "$1" diff --quiet -- "$sc_out"; then echo "the plugin's copy of the server was already current ($sc_took)"; return 0; fi
    if git -C "$1" add "$sc_out" >/dev/null 2>&1 && git -C "$1" commit -q -m "Rebuild the plugin's copy of the server" >/dev/null 2>&1; then
      echo "rebuilt the plugin's copy of the server from the batch's tree ($sc_took)"; return 0
    fi
    sc_err="the rebuilt copy could not be committed"
  fi
  git -C "$1" checkout -q HEAD -- "$sc_out" >/dev/null 2>&1 || true
  sc_why=$(printf '%s\n' "$sc_err" | tr -d '\r' | grep -m 1 -E 'Error|error|could not' | sed 's/^[[:space:]]*//' | cut -c1-200)
  echo "could not rebuild the plugin's copy of the server (${sc_why:-no reason given}); the batch goes on with the copy it has, and its own test will say if that copy is stale"
  return 0
}

# server_copy_needed FILES: "yes" when a change with these files (paths, one a line) can leave the copy stale for what
# lands: the server's source, the code it reads, the generator, the packages it is built with, or the copy itself. Pure.
server_copy_needed() {
  if printf '%s\n' "$1" | tr -d '\r' | grep -qE '^(packages/(core|mcp)/|scripts/mcp/|pnpm-lock\.yaml$|plugin/console/mcp-server\.generated\.js$)'; then echo yes; else echo no; fi
}

# serial_server_copy PR HEAD BRANCH MERGE_BASE: a change landing alone lands only when the copy is right for the tree
# main will hold (#5252). Main is merged into the change in the batch folder and the copy built there; when it differs,
# that is pushed on the change's branch, its checks run again, and this ends 0: it does not land on this head. Ends 1,
# saying nothing, when the copy is right or the change cannot make it stale; a copy that cannot be built never holds a
# change, as in a batch.
serial_server_copy() {
  ssc_out=plugin/console/mcp-server.generated.js
  gitb cat-file -e "$2:scripts/mcp/generate.mjs" 2>/dev/null && gitb cat-file -e "$2:$ssc_out" 2>/dev/null || return 1
  [ "$(server_copy_needed "$(gitb diff --name-only "$4" "$2" 2>/dev/null)")" = yes ] || return 1
  main_dir=$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p' | tr -d '\r')
  [ -n "$main_dir" ] && [ -d "$main_dir" ] || main_dir=$(pwd)
  wt=${QUEUE_WORKTREE:-"$(cd "$main_dir/.." && pwd)/$(basename "$main_dir")-wt-batch"}
  ! command -v batch_folder_repair >/dev/null 2>&1 || batch_folder_repair "$wt" "$(date +%Y-%m-%d-%H%M)" | while IFS= read -r ssc_l; do say "$ssc_l"; done
  if git -C "$wt" rev-parse --git-dir >/dev/null 2>&1; then git -C "$wt" checkout -q -B queue-server-copy "$2" >/dev/null 2>&1
  else git worktree add -q -B queue-server-copy "$wt" "$2" >/dev/null 2>&1; fi || { say "#$1: the folder to build the plugin's copy of the server in could not be made ready; it lands with the copy it has."; return 1; }
  if ! git -C "$wt" merge -q --no-edit -m "Merge $base into $3" "origin/$base" >/dev/null 2>&1; then
    git -C "$wt" merge --abort >/dev/null 2>&1 || true
    return 1
  fi
  ! command -v ensure_modules >/dev/null 2>&1 || ensure_modules
  ssc_line=$(server_copy_refresh "$wt" "origin/$base")
  case "$ssc_line" in
    rebuilt*) ;;
    "could not"*) say "#$1: $ssc_line"; return 1 ;;
    *) return 1 ;;
  esac
  if ! git -C "$wt" push -q origin "HEAD:$3" >/dev/null 2>&1; then
    batch_line "$1" "not merged" "the plugin's copy of the server is out of date for what main would hold, and the rebuilt one could not be pushed to its branch; tried again next round"
    return 0
  fi
  ! command -v sync_worktree >/dev/null 2>&1 || sync_worktree "$3"
  batch_line "$1" "waiting" "the plugin's copy of the server was rebuilt on its branch for what main would hold; CI runs again before it lands"
  if [ -z "$QUEUE_IN_DRAIN" ] && [ -z "${serial_copied:-}" ]; then
    serial_copied=1; sleep "${QUEUE_COPY_SETTLE:-20}"; rm -f "$flaky_dir/pr-$1.tsv" 2>/dev/null
    if wait_for_run "$1" "$3"; then serial_one "$1"; fi
  fi
  return 0
}
