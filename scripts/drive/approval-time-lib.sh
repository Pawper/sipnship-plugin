#!/bin/sh
# What the approval check says of its own time, and the units it carries from look to look (#5840). Sourced by approval.sh.

# ap_begin: the check's clock starts; the steps of the last check are forgotten.
ap_begin() {
  ap_t0=$(date +%s); mkdir -p .scratch/drive 2>/dev/null; rm -f .scratch/drive/approval-steps.txt .scratch/drive/approval-unfinished.txt 2>/dev/null
  UNIT_LINES=.scratch/drive/issue-lines.tsv; : > "$UNIT_LINES" 2>/dev/null; AP_PROBED=""; ap_bound_reads
}

# ap_counts (#7366): the comment counts unready_left_out read, for comments_page here and in claim.sh, so a holder read
# does not ask for its issue's count first. An issue near a page's end (over 90) is asked about as before.
ap_counts() {
  COMMENT_COUNTS=$(awk -F'\t' '$2 ~ /^[0-9]+$/ && $2 + 0 <= 90 { print $1 "\t" $2 }' "$UNIT_LINES" 2>/dev/null); export COMMENT_COUNTS
}

# ap_probes_start GOALS HERE (#7366): where a goal needs an agent, the worktree check and the commands check run beside
# the fitting, not after it. ap_probes_wait waits for them; ap_probe_of NAME HERE prints what one said, running it
# itself where none was started or it said nothing.
ap_probes_start() {
  printf '%s\n' "$1" | grep -qE '^(dispatch|start-next|start-now|fix|fix-pr) ' || return 0
  AP_PROBED=1
  sh "$2/worktree-access.sh" > .scratch/drive/approval-worktree-access.txt 2>/dev/null &
  ap_probe_one=$!
  sh "$2/commands-access.sh" > .scratch/drive/approval-commands-access.txt 2>/dev/null &
  ap_probe_two=$!
}
ap_probes_wait() { [ -z "${AP_PROBED:-}" ] || wait "$ap_probe_one" "$ap_probe_two" 2>/dev/null || :; }
ap_probe_of() {
  if [ -n "${AP_PROBED:-}" ] && [ -s ".scratch/drive/approval-$1.txt" ]; then cat ".scratch/drive/approval-$1.txt"; else sh "$2/$1.sh"; fi
}

# ap_stage NAME: say the step just finished and the seconds so far, in .scratch/drive/approval-steps.txt (and on stderr with
# APPROVAL_SHOW set, so no caller that reads both streams sees them). Past APPROVAL_SECONDS the check ends with the step and
# the time it took, never silently: a tick cut off from outside says only that the check ran past its limit. Once the round
# is settled the reading is done and what is left is short, so from there on the check finishes and starts what was approved
# (#6785): ending there threw the whole read away for the next look to do again.
ap_stage() {
  ap_el=$(( $(date +%s) - ap_t0 )); mkdir -p .scratch/drive 2>/dev/null; echo "approval: step $1, ${ap_el}s in" >> .scratch/drive/approval-steps.txt 2>/dev/null; [ -z "${APPROVAL_SHOW:-}" ] || echo "approval: step $1, ${ap_el}s in" >&2
  case "$1" in "round settled"|"units fitted"|fitted|"worktree checked"|"commands checked") return 0 ;; esac
  [ "$ap_el" -lt "${APPROVAL_SECONDS:-90}" ] || { echo "nothing: the approval check ran out of time after ${ap_el}s, in the step \"$1\" (its limit is ${APPROVAL_SECONDS:-90}s); the proposal stays approved and the next tick reads it again"; : > .scratch/drive/approval-unfinished.txt 2>/dev/null; exit 0; }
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

# A slow read never leaves a look with nothing said, and never reads as "nothing there" (#6010). Each GitHub read
# of the check has its own limit, as the plan's have (APPROVAL_READ_SECONDS, 20; 30 for one of many pages; never
# past the check's own limit, though never under 5). A read cut there is noted by name in
# .scratch/drive/approval-cut.txt, and ap_cut_gate holds what depended on knowing it. A write is never cut.
AP_CUT_FILE=.scratch/drive/approval-cut.txt

# ap_read_name ARGS...: what a cut read was reading, in plain words.
ap_read_name() {
  case " $* " in
    *" api graphql "*) echo "several issues at once" ;;
    *" api user "*) echo "who you are signed in as" ;;
    *labels=drive*) echo "the drive issue" ;;
    */comments*) arn="$*"; arn=${arn#*/issues/}; echo "the comments on #${arn%%/*}" ;;
    *labels=state:in-progress*) echo "the list of work in progress" ;;
    */pulls*) echo "the open changes" ;;
    *matching-refs*) echo "the branches" ;;
    *) echo "an answer from GitHub" ;;
  esac
}

# ap_bound_reads: from here on this shell's own gh reads are bounded. With no gh on the path, or no timeout, gh is left as it is.
ap_bound_reads() {
  mkdir -p .scratch/drive 2>/dev/null; rm -f "$AP_CUT_FILE" 2>/dev/null
  ap_gh_bin=$(command -v gh 2>/dev/null)
  case "$ap_gh_bin" in */*) ;; *) return 0 ;; esac
  command -v timeout >/dev/null 2>&1 || return 0
  gh() {
    case " $* " in
      *" api graphql "*"query=query("*) ;;  # a query only reads, so it is bounded as any read is
      *" -f "*|*" -F "*|*" --field "*|*" --raw-field "*|*" --input "*|*" -X POST "*|*" -X PATCH "*|*" -X PUT "*|*" -X DELETE "*) "$ap_gh_bin" "$@"; return $? ;;
    esac
    [ "${1:-}" = api ] || { "$ap_gh_bin" "$@"; return $?; }
    apg_t=${APPROVAL_READ_SECONDS:-20}; case " $* " in *" --paginate "*) [ "$apg_t" -ge 30 ] || apg_t=30 ;; esac
    apg_left=$(( ${APPROVAL_SECONDS:-90} - $(date +%s) + ap_t0 )); [ "$apg_left" -ge 5 ] || apg_left=5; [ "$apg_t" -le "$apg_left" ] || apg_t=$apg_left
    timeout -k 5 "$apg_t" "$ap_gh_bin" "$@"; apg_rc=$?
    case "$apg_rc" in 124|137) ap_read_name "$@" >> "$AP_CUT_FILE" 2>/dev/null ;; esac
    return "$apg_rc"
  }
}

# ap_claim_read N (#7074): one issue's holder, as `claim.sh N blocked` prints it, but never past the check's own time. These reads
# run after the round is settled, where the check no longer stops itself, so on a large board one slow read held the whole look until
# it was cut from outside at the "units fitted" step with nothing started. A read cut here is noted like any other cut read, and
# ap_cut_gate holds the goals that start an agent, saying so, so the look ends in its own words and the next one reads again.
ap_claim_read() {
  command -v timeout >/dev/null 2>&1 || { sh "$here/claim.sh" "$1" blocked 2>/dev/null; return 0; }
  apc_left=$(( ${APPROVAL_SECONDS:-90} - $(date +%s) + ap_t0 )); [ "$apc_left" -ge "${APPROVAL_CLAIM_MIN:-10}" ] || apc_left=${APPROVAL_CLAIM_MIN:-10}
  timeout -k 5 "$apc_left" sh "$here/claim.sh" "$1" blocked 2>/dev/null; apc_rc=$?
  case "$apc_rc" in 124|137) echo "the holders of the work to start" >> "$AP_CUT_FILE" 2>/dev/null ;; esac
  return 0
}

# ap_cut_reads: the reads cut so far, "A, B"; nothing when none. Under Auto Drive who is signed in decides
# nothing (approval.sh's $auto), so that one is not counted.
ap_cut_reads() {
  [ -s "$AP_CUT_FILE" ] || return 0
  awk -v auto="${auto:-}" '!(auto ~ /^on/ && $0 == "who you are signed in as") && !seen[$0]++ { out = out (out == "" ? "" : ", ") $0 } END { if (out != "") print out }' "$AP_CUT_FILE"
}

# ap_cut_gate [APPROVED]: with no read cut, nothing. With no APPROVED (before the goals are read) the check ends
# saying which read was slow. With APPROVED, its goals that start an agent are held, since what is running could
# not be read; the others still go, and the check ends there. Reads $reply_by.
ap_cut_gate() {
  apc_what=$(ap_cut_reads); [ -n "$apc_what" ] || return 0
  apc_why="GitHub did not answer in time when the approval read $apc_what, so no new work is started this look; the proposal stays approved and the next look reads it again"
  [ $# -gt 0 ] || { echo "nothing: $apc_why"; exit 0; }
  printf '%s\n' "$1" | grep -qE '^(dispatch|merge-main|fix|start-next|start-now) ' || return 0
  apc_rest=$(printf '%s\n' "$1" | grep -vE '^(dispatch|merge-main|fix|start-next|start-now) ')
  if [ -z "$(printf '%s\n' "$apc_rest" | grep -v '^held: ')" ]; then echo "nothing: $apc_why"; exit 0; fi
  printf '%s\nheld: %s\napproved by %s\n' "$apc_rest" "$apc_why" "${reply_by:-}"
  exit 0
}
