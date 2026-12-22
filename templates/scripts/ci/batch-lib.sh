#!/bin/sh
# Pure helpers for the merge queue's batch mode. Nothing here calls git or
# gh, so every function is tested with strings in tests/run.sh; the
# exceptions are batch_folder_repair, tested on a scratch repository, and
# the two readers of the build machines below, tested with a stand-in gh.
#
# The functions live in queue/rules-*.sh, beside this file, one library a
# step. A plain sh cannot say where a sourced file is, so the folder is
# found: bash says (BASH_SOURCE), and a caller names its own folder ($here,
# or the repository's scripts/ci) before it sources this file.
bl_dir=""
for bl_c in "$(dirname "${BASH_SOURCE:-.}")" "${here:-.}" "${here:-.}/ci" scripts/ci "${root:-.}/templates/scripts/ci"; do
  if [ -f "$bl_c/queue/rules-batch.sh" ]; then bl_dir=$bl_c; break; fi
done
if [ -z "$bl_dir" ]; then echo "batch-lib.sh: the queue/ folder beside it was not found" >&2; return 1; fi
. "$bl_dir/queue/rules-batch.sh"
. "$bl_dir/queue/rules-drain.sh"
. "$bl_dir/queue/rules-cause.sh"
. "$bl_dir/queue/budget.sh"
. "$bl_dir/queue/rules-rerun.sh"
. "$bl_dir/queue/rules-serial.sh"
. "$bl_dir/queue/rules-requests.sh"
. "$bl_dir/queue/rules-keep.sh"
. "$bl_dir/queue/rules-kept-list.sh"
# The sign-off place's helpers ship with the queue. A checkout that lacks them keeps the queue, with no place: every
# runner is a build machine, and no sign-off is kept, stopped or started again.
if [ -f "$bl_dir/signoff-lib.sh" ]; then . "$bl_dir/signoff-lib.sh"; else
  signoff_marks() { :; }; signoff_runner_keep() { return 0; }; signoff_build_runners() { printf '%s\n' "$1" | tr -d '\r'; }
  signoff_other_jobs() { printf '%s\n' "$1" | tr -d '\r'; }; signoff_restart() { return 1; }
fi
# build_runners: GitHub's runner list as "id<TAB>name<TAB>status<TAB>labels<TAB>busy" a line, the build machines
# only (signoff_build_runners: never the sign-off place); fails when the list cannot be read. build_runner_counts:
# their "online<TAB>busy<TAB>idle", nothing when unread. Every count of machines online or free in the queue, its
# published state and pr-checks.sh reads these. With batch_folder_repair, the only functions here that call gh.
build_runners() {
  br=$(gh api 'repos/{owner}/{repo}/actions/runners?per_page=100' --jq '.runners[] | [.id, .name, .status, ([.labels[].name] | join(",")), (.busy | tostring)] | @tsv' 2>/dev/null) || return 1
  signoff_build_runners "$br" "$(signoff_marks)"
}
build_runner_counts() {
  brc=$(build_runners) || return 0
  printf '%s\n' "$brc" | awk -F'\t' 'NF >= 5 && $3 == "online" { o++; if ($5 == "true") b++; else i++ } END { printf "%d\t%d\t%d\n", o, b, i }'
}
. "$bl_dir/queue/rules-deploy.sh"
. "$bl_dir/queue/rules-checkout.sh"
. "$bl_dir/queue/rules-generated.sh"
. "$bl_dir/queue/rules-place.sh"
. "$bl_dir/queue/rules-red.sh"
. "$bl_dir/queue/rules-rescue.sh"
. "$bl_dir/queue/rules-due.sh"
