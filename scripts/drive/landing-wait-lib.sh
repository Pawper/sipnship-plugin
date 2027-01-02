#!/bin/sh
# An agent that built nothing because a count or a day has not come says so as it releases its claim (#7386):
# "waits for 20 landings", or "not before 2027-01-05" (the day is also held by plan-holds-lib.sh). The plan holds the
# issue, saying what it waits for, until the condition is met or the issue changes: its text is edited, or someone
# writes on it after the note. Sourced by plan-ready-lib.sh, whose program runs the words below after its own
# built_nothing and text_stamp. No apostrophe may appear in LANDING_AWK.

# LANDING_WORDS: the ways a count of landings is written, for the awk below and for the shell.
LANDING_WORDS='(waits? for|waiting for|until|once|after) [0-9]+ (more )?(landings?|(changes?|pull requests?) (to land|have landed|has landed|land))'

LANDING_AWK='
  # The count of landings a release note names on its first line, or 0.
  function landings_named(t,   s, r) {
    s = tolower(t); sub(/\\n.*/, "", s)
    if (!match(s, ENVIRON["PR_LANDING_WORDS"])) return 0
    r = substr(s, RSTART, RLENGTH); match(r, /[0-9]+/)
    return substr(r, RSTART, RLENGTH) + 0
  }
  # 1 when the note says "not before DAY" and DAY, the owners local day, has come.
  function day_has_come(t,   s) {
    s = tolower(t); sub(/\\n.*/, "", s)
    if (!match(s, /(not( to start)?|cannot (be )?start(ed)?) before:? +([a-z]+,? +)?[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) return 0
    s = substr(s, RSTART, RLENGTH)
    return substr(s, length(s) - 9) <= ENVIRON["PR_TODAY"]
  }
  # How many changes landed after SINCE, seconds since 1970; -1 when the landed changes could not be read.
  function landed_since(since,   l, n, path) {
    path = ENVIRON["PR_LANDED"]; if (path == "" || (getline l < path) < 0) return -1
    n = 0
    do { sub(/\r$/, "", l); if (l == "unread") { n = -1; break } if (l + 0 > since) n++ } while ((getline l < path) > 0)
    close(path)
    return n
  }
  # What the newest release of NUM waits for. "" when it names no condition or the condition no longer holds it (then
  # cond_met is 1 when a named condition is over, so the note itself holds nothing); else the words of the hold.
  # READ says the comments were read this look; else what an earlier look kept (KEEP) stands while the text is the same.
  # Prints the C line that keeps it.
  function landing_wait(num, read, notes, stamp, keep,   k, want, since, got) {
    cond_met = 0
    split(keep, k, "|")
    if (read) {
      if (built_nothing(notes) == "") { if (keep != "") print "C\t" num "\t"; return "" }
      if (day_has_come(nbfull)) { cond_met = 1; return "" }
      want = landings_named(nbfull)
      if (!want) { if (keep != "") print "C\t" num "\t"; return "" }
      since = utc_seconds(nbat)
      if (k[1] + 0 == want && k[2] + 0 == since && k[3] != "") { if (k[3] != stamp) { cond_met = 1; return "" } }
      print "C\t" num "\t" want "|" since "|" stamp
    } else {
      want = k[1] + 0; since = k[2] + 0
      if (!want || k[3] != stamp) return ""
    }
    got = since ? landed_since(since) : -1
    if (got >= want) { cond_met = 1; return "" }
    return "Waits for " want " more change" (want == 1 ? "" : "s") " to land" (got < 0 ? "; how many have could not be counted this look" : " (" got " so far)") ", as the agent that was started on it said; no agent is started until then, or until the issue changes"
  }
'

# landing_times_read DIR: writes DIR/landed, one line for each change merged lately (its time, seconds since 1970), when
# a release note of this look, or a wait an earlier look kept, names a count. A batch pull request is not a landing of
# its own: its members are. Three pages of the newest closed pull requests, REST. "unread" when the read failed.
landing_times_read() {
  grep -qsiE "$LANDING_WORDS" "$1"/[0-9]* || [ -s .scratch/drive/landing-waits.tsv ] || return 0
  : > "$1/landed"
  for lt_page in 1 2 3; do
    lt_out=$(gh api "repos/{owner}/{repo}/pulls?state=closed&sort=updated&direction=desc&per_page=100&page=$lt_page" --jq '.[] | if .merged_at == null or ((.head.ref // "") | startswith("batch-")) then "-" else (.merged_at | fromdateiso8601) end' 2>/dev/null) || { echo unread > "$1/landed"; return 0; }
    [ -n "$lt_out" ] || break
    printf '%s\n' "$lt_out" | tr -d '\r' | grep -v '^-$' >> "$1/landed"
  done
  return 0
}
