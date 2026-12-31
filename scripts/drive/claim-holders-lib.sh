#!/bin/sh
# The holder of every dispatched issue, read at once (#5840). Sourced by approval.sh before fit-lib.sh.

# claim_holders_read: for each issue the approved dispatch goals name, one `claim.sh N holder` process, all running together, each
# leaving its first line in a file of the directory cd_dir (claimed_dispatches reads them and removes the directory). One issue's read
# (the claim comments, the runs they name and the service's own claims) takes seconds, and the reads do not depend on each other.
# Every read is the fresh one claim.sh makes; none is shared or kept. Without a directory, claimed_dispatches reads in turn.
# ap_claim_read (approval-time-lib.sh) bounds a read by the check's time; where that library is not loaded, the read is unbounded as before.
command -v ap_claim_read >/dev/null 2>&1 || ap_claim_read() { sh "$here/claim.sh" "$1" blocked 2>/dev/null; }
claim_holders_read() {
  cd_dir=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null) || cd_dir=""
  [ -n "$cd_dir" ] || return 0
  for cd_n in $(printf '%s\n' "$approved" | grep '^dispatch ' | while IFS= read -r cd_l; do goal_nums "$cd_l"; done | sort -u); do
    ( ap_claim_read "$cd_n" | head -n 1 > "$cd_dir/$cd_n" ) &
  done
  wait
  # An issue a note holds, or whose notes could not be read, says so beside the line that leaves it out (#6803).
  for cd_f in "$cd_dir"/*; do
    [ -f "$cd_f" ] || continue
    cd_why=$(sed -n 's/^note	//p' "$cd_f")
    [ -z "$cd_why" ] || approved="$approved
held: #${cd_f##*/}: $cd_why"
  done
}
