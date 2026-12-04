#!/bin/sh
# The plan's snapshot rows in one pass (#3876). Sourced by plan.sh after owner-lib.sh, whose awk
# functions (owner_awk_lib) it runs for the owner-decision reading. The rows are the ones the
# per-row reading made, read in one awk program instead of a shell loop that started a handful of
# processes for every issue and pull request: on a board of 100 issues and 30 pull requests that
# loop was over two thousand process starts and two minutes of a 150-second plan, on a machine
# where each start costs tens of milliseconds.

# snapshot_rows FACTS RULES OWNER_PHRASES
# FACTS are board-now.sh's lines; RULES the text of scripts/ci/classes.txt (empty: every pull request
# is "app"); OWNER_PHRASES one phrase a line (.claude/project-drive.json's ownerDecisions). Prints the
# pr, red and issue rows, with no network call and one process. An issue the drive already judged to
# need no ask (.scratch/drive/no-ask.txt) is never an owner-decision candidate.
snapshot_rows() {
  sr_noask=""; [ -f .scratch/drive/no-ask.txt ] && sr_noask=$(cat .scratch/drive/no-ask.txt 2>/dev/null)
  printf '%s\n' "$1" | SR_RULES=$2 OD_PHRASES=$3 OD_NOASK=$sr_noask awk -F'\t' -v OFS='\t' "$(owner_awk_lib)$(labels_awk)$(snapshot_rows_awk)"
}

# labels_awk: labels_facts (labels-lib.sh) as awk functions, for a pass over the board: label_facts(LABELS) sets st (the
# State, lowercased, inner spaces as dashes, "none" with none), standing (the drive or audit label) and red (ci-red).
labels_awk() {
  cat <<'EOF_LABELS_AWK'

function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
function label_facts(labels,   n, a, i, l, v) {
  st = "none"; standing = 0; red = 0
  n = split(labels, a, ",")
  for (i = 1; i <= n; i++) {
    l = trim(a[i])
    if (tolower(substr(l, 1, 6)) == "state:") { if (st == "none") { v = tolower(trim(substr(l, 7))); gsub(/[ \t]+/, "-", v); st = v } }
    else if (tolower(l) == "drive" || tolower(l) == "audit") standing = 1
    else if (l == "ci-red") red = 1
  }
}
EOF_LABELS_AWK
}

# snapshot_rows_awk: the program, printed, so a test reads it as the plan runs it.
snapshot_rows_awk() {
  cat <<'EOF_AWK'

# A shell glob as a whole-string regex, as classify_paths' case reads it (scripts/ci/lib.sh): * any text,
# a slash too, ? one character, [...] a set, [!...] its complement.
function glob_re(g,   r, i, c, j) {
  r = "^"
  for (i = 1; i <= length(g); i++) {
    c = substr(g, i, 1)
    if (c == "*") r = r ".*"
    else if (c == "?") r = r "."
    else if (c == "[" && (j = index(substr(g, i + 1), "]")) > 0) {
      c = substr(g, i + 1, j - 1); if (substr(c, 1, 1) == "!") c = "^" substr(c, 2)
      r = r "[" c "]"; i += j
    }
    else if (c ~ /[\\.^$+(){}|]/) r = r "\\" c
    else r = r c
  }
  return r "$"
}
# classify_paths' answer for one path: the class of the first rule line with a pattern that matches, else other.
function class_of(p,   i, k) {
  for (i = 1; i <= nrule; i++) for (k = 1; k <= npat[i]; k++) if (p ~ pat[i, k]) return rcls[i]
  return "other"
}
# A pull request is "app" when any path it changes is app, other, tests or data; "other" otherwise, and with no paths.
function pr_class(paths,   n, a, i, p, c) {
  if (ENVIRON["SR_RULES"] == "") return "app"
  gsub(/\r/, "", paths); gsub(/\\/, "/", paths)
  n = split(paths, a, ",")
  for (i = 1; i <= n; i++) {
    p = a[i]; if (p == "") continue
    c = class_of(p)
    if (c == "app" || c == "other" || c == "tests" || c == "data") return "app"
  }
  return "other"
}
BEGIN {
  owner_setup()
  nr = split(ENVIRON["SR_RULES"], rl, "\n")
  for (i = 1; i <= nr; i++) {
    line = rl[i]; sub(/#.*/, "", line); gsub(/\r/, "", line)
    m = split(line, w, /[ \t]+/); k = 0; cls = ""
    for (j = 1; j <= m; j++) { if (w[j] == "") continue; if (cls == "") cls = w[j]; else words[++k] = w[j] }
    if (k < 1 || substr(cls, 1, 1) == "!") continue
    nrule++; rcls[nrule] = cls; npat[nrule] = k
    for (j = 1; j <= k; j++) pat[nrule, j] = glob_re(words[j])
  }
}
$1 == "pr" {
  ci = ($4 == "SUCCESS") ? "green" : ($4 == "FAILURE" || $4 == "ERROR") ? "red" : "pending"
  print "pr", $2, $3, ci, tolower($5), pr_class($7)
  next
}
$1 == "issue" {
  label_facts($4)
  # A red main's issue is the fix-main goal alone: never also a ready issue to dispatch (#1879).
  if (red) { print "red", $2; if (st == "ready") next }
  # The drive and audit issues are never dispatched.
  if (standing && st == "ready") next
  if (st == "ready") print "issue", $2, $3, "ready", owner_fields($2, $3, $6)
  else if (st == "in-progress" || st == "waiting-on-owner" || st == "blocked") print "issue", $2, $3, st, "no"
}
EOF_AWK
}
