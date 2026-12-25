#!/bin/sh
# What the approval check says of its own time, and the units it carries from look to look (#5840). Sourced by approval.sh.

# ap_begin: the check's clock starts; the steps of the last check are forgotten.
ap_begin() { ap_t0=$(date +%s); rm -f .scratch/drive/approval-steps.txt 2>/dev/null; }

# ap_stage NAME: say the step just finished and the seconds so far, in .scratch/drive/approval-steps.txt (and on stderr with
# APPROVAL_SHOW set, so no caller that reads both streams sees them). Past APPROVAL_SECONDS the check ends with the step and
# the time it took, never silently: a tick cut off from outside says only that the check ran past its limit.
ap_stage() {
  ap_el=$(( $(date +%s) - ap_t0 )); mkdir -p .scratch/drive 2>/dev/null; echo "approval: step $1, ${ap_el}s in" >> .scratch/drive/approval-steps.txt 2>/dev/null; [ -z "${APPROVAL_SHOW:-}" ] || echo "approval: step $1, ${ap_el}s in" >&2
  [ "$ap_el" -lt "${APPROVAL_SECONDS:-90}" ] || { echo "nothing: the approval check ran out of time after ${ap_el}s, in the step \"$1\" (its limit is ${APPROVAL_SECONDS:-90}s); the proposal stays approved and the next tick reads it again"; exit 0; }
}

# carry_cutoff: the oldest time a proposal can have and still be carried (CARRY_SECONDS, ninety minutes unless set).
carry_cutoff() {
  cc_at=$(( $(date +%s) - ${CARRY_SECONDS:-5400} ))
  date -u -d "@$cc_at" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$cc_at" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null
}

# carry_awk: awk functions for the reply reader (appended to reply_awk). Under Auto Drive a unit an earlier look proposed and no
# round started is carried into a newer look's proposal, unless the newer one holds that unit back and says so (its held list
# names the issue) or already has it: an approved proposal is not lost to the next, different look. carry(BODY) reads the
# globals goals, named, cutoff and the line's time; drop_carried(NAMED) forgets what a started round took.
carry_awk='
  function drop_carried(nm,   g) { for (g in pg) if (shares(nm, " " substr(g, 10) " ")) delete pg[g] }
  function carry(b,   heldtxt, carried, g, m, k, keep, n, i, nl) {
    heldtxt = b; if (!sub(/.*"held":/, "", heldtxt)) heldtxt = ""
    carried = ""; delete npg
    for (g in pg) {
      if (pg[g] < cutoff) { delete pg[g]; continue }
      m = split(substr(g, 10), pw, " "); keep = 1
      for (k = 1; k <= m; k++) if (index(named, " " pw[k] " ") || heldtxt ~ ("(^|[^0-9])" pw[k] "([^0-9]|$)")) keep = 0
      if (keep) { carried = carried g "\n"; npg[g] = pg[g] }
    }
    n = split(goals, gl, "\n"); for (i = 1; i <= n; i++) if (gl[i] != "" && !(gl[i] in npg)) npg[gl[i]] = $1
    delete pg; for (g in npg) pg[g] = npg[g]
    if (carried != "") { goals = goals carried; named = dispatched(goals) }
  }'
