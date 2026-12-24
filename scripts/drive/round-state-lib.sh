#!/bin/sh
# Pure helpers for what the drive's started round is doing (specs/010-work): which
# of its units are running, which issues they hold out of dispatch, and
# whether a pull request's newest commit is still waiting on its checks.
# Nothing here runs git or gh; every function takes text and prints text,
# and tests/run.sh covers each. Sourced by approval.sh and plan.sh.

# running_round COMMENTS IN_PROGRESS [OPEN_PRS [ALL_OPEN]]
# COMMENTS are the drive issue's comments, one per line. IN_PROGRESS is the
# open issues labeled In progress, one number per line. Prints the issues
# of the latest started round (its units, not its held work) that still
# hold it, space separated: while any does, that round is running and no
# other starts. Nothing when the round is over: one change closes its issue, so a
# round whose pull requests have all merged or closed, or whose issues have all
# closed, is over.
#
# A unit also counts as running while its pull request is open, whatever
# State its issues show (a change held for the builder's read leaves them
# Ready): OPEN_PRS, a third argument, is the open pull requests' numbers one
# per line, and every issue of a started unit whose "pr" is among them is
# running. It stops when the pull request merges or the unit is set aside.
#
# A unit's pull request merging or closing ends its hold on an issue the
# pull request did not name, whatever State that issue still shows: ALL_OPEN,
# a fourth argument, is every open pull request's number (held ones too), one
# per line, and when it is given, an issue of a unit whose "pr" is not among
# them is no longer held by that stale label. A unit with no "pr" yet, or
# whose pull request is open (held or not), holds as before.
#
running_round() {
  rr_units=$(started_units "$1")
  [ -n "$rr_units" ] || return 0
  printf '%s\n' "$rr_units" | awk -F'\t' -v inprog="$2" -v open="${3:-}" -v haveall="${4+yes}" -v all="${4:-}" -v unsettled="${5:-}" '
    BEGIN {
      n = split(all, a, "\n"); for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); if (a[i] != "") ao[a[i]] = 1 }
      n = split(inprog, a, "\n"); for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); if (a[i] != "") ip[a[i]] = 1 }
      n = split(open, a, "\n"); for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); if (a[i] != "") op[a[i]] = 1 }
    }
    {
      landed = (haveall == "yes" && $1 != "" && !($1 in ao))
      m = split($2, is, " ")
      for (i = 1; i <= m; i++) {
        hold = (!landed && (is[i] in ip)) || ($1 != "" && ($1 in op))
        if (hold && !(is[i] in seen)) { seen[is[i]] = 1; out = out (out == "" ? "" : " ") is[i] }
      }
    }
    END {
      # An issue the round took and has not settled holds it too (settle-lib.sh, #2128): the round is over only when every issue is settled.
      n = split(unsettled, a, "\n"); for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); if (a[i] != "" && !(a[i] in seen)) { seen[a[i]] = 1; out = out (out == "" ? "" : " ") a[i] } }
      if (out != "") print out
    }'
}

# HOLD_WORDS_JQ_DEF: a jq definition, hold_words, run on one pull request: the sentence of its title or body that holds the change for the owner's (or builder's) read, or "". Only a sentence that speaks of this change counts (#4729): one that opens with "this ..." (change, draft, design, spec, mocks), or with "held" or "waits" and no other subject. A sentence about other work ("that work waits for the owner's read of the spec"), a bullet of a "not done here" list, or a later step never does; where that cannot be told plainly, the label and the "Queue: hold" line decide. The apostrophe is matched as any one character so the program holds no quote.
HOLD_WORDS_JQ_DEF='def hold_words: ((.title // "") + ". " + (.body // "")) | [splits("[.!?:][ \t]+|\r?\n")] | map(select(test("^[ \t]*[^-*[:space:]]") and test("draft[^.]{0,80}(for (the )?(owner|builder|your)(.s)? read|to read)|(held|waits?) for (the )?(owner|builder|your)(.s)? read|(owner|builder)(.s)? (to )?read (it|the draft)|its (own )?design[^.]{0,40}(held|waiting|waits|awaits)"; "i") and test("^[ \t]*(an? (draft|design|spec)|this (change|pull request|draft|design|spec|mocks?)|it|its|held|holds?|waits?|waiting|draft|design|spec|mocks?)\\b"; "i") and (test("not done|not here|later|follow-?up|other|next|separate|that work|those"; "i") | not))) | (first // "") | .[0:120]; '

# A round that only waits on the owner holds no agent and no runner (#2030), so the approval step reads
# its issues and pull requests through these two filters (jq programs, run on the REST lists):
# RUNNING_ISSUES_JQ prints the number of each open issue that is In progress and not also waiting on
# the owner; HELD_PRS_JQ prints "NUMBER<TAB>held" for each open pull request, held by the queue:hold or
# hold label or by a "Queue: hold" line in its body (the plan's own reading, held_by in round-lib.sh).
RUNNING_ISSUES_JQ='.[] | select(([.labels[].name | ascii_downcase] | index("state:waiting-on-owner")) == null) | .number'
HELD_PRS_JQ='.[] | [.number, ((([.labels[].name | ascii_downcase] | (index("queue:hold") // index("hold"))) != null) or (((.body // "") | test("(^|\n)Queue: hold"; "i")))] | @tsv'
# PULL_LINES_JQ: "NUMBER<TAB>held<TAB>CLOSES<TAB>REFS" for each open pull request, the plan's pull-line shape (held-running-lib.sh), so the approval reads which issues only a held pull request names by the same rule as the plan (#2128).
# held is also "yes" for a design/spec/mocks change that says in its own title or body it is held for the
# owner's (or builder's) read, whatever label or "Queue: hold" line it does or does not carry: the same
# wording reads_held() (reads-held-lib.sh) reads from an issue, read here from the pull request itself, so
# a round the drive is approving never disagrees with the round it already proposed (#2598). A hold read only from that wording is "words", settled by pull_lines_settle (stale-hold-lib.sh): the builder's answer ends it (#4781).
PULL_LINES_JQ="$HOLD_WORDS_JQ_DEF"'.[] | [.number, (if ((([.labels[].name | ascii_downcase] | (index("queue:hold") // index("hold"))) != null) or ((.body // "") | test("(^|\n)Queue: hold"; "i"))) then "yes" elif ((hold_words) != "") then "words" else "no" end), ((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(",")), ((.body // "") | [scan("(?i)\\b(?:refs?|references|spec for|part of|relates to|related to):? #([0-9]+)") | .[0]] | join(","))] | @tsv'

# started_units COMMENTS
# The units of the latest started round on the drive issue (its sipnship-
# proposal marker, not its held work), one "PR<TAB>ISSUES" line each: PR is
# the unit's open-able pull request number (empty before one is opened),
# ISSUES the unit's issue numbers, space separated.
started_units() {
  printf '%s\n' "$1" | tr -d '\r' | grep -F 'sipnship-proposal {"status":"started"' | tail -n 1 \
    | sed 's/.*sipnship-proposal {"status":"started",//; s/"held":.*//' | awk '
      {
        n = split($0, parts, /\{"issues":/)
        for (i = 2; i <= n; i++) {
          p = parts[i]; iss = p; sub(/\].*/, "", iss); sub(/^\[/, "", iss); gsub(/ /, "", iss); gsub(/,/, " ", iss)
          pr = ""; if (match(p, /"pr":[0-9]+/)) pr = substr(p, RSTART + 5, RLENGTH - 5)
          if (iss != "") print pr "\t" iss
        }
      }'
}

# approval_round_file COMMENTS DIR: the plan's local round file (.scratch/drive/round.txt) after an approval holds the
# round the approval read, the latest proposed one on the drive issue, so the unit lines the drive copies into the
# started round name what was approved (#5753). A look that ran short, or whose publish failed, can leave its own
# unpublished plan in the file; that is kept beside it as round.unpublished.txt. COMMENTS are approval.sh's
# "created_at<TAB>login<TAB>body" lines, DIR the folder of standing-round.js. With no published round the file stays.
approval_round_file() {
  ar_row=$(printf '%s\n' "$1" | grep -F 'sipnship-proposal {"status":"proposed"' | tail -n 1)
  [ -n "$ar_row" ] || return 0
  ar_file=.scratch/drive/round.txt
  mkdir -p .scratch/drive 2>/dev/null || return 0
  printf '%s\n' "$ar_row" | node "$2/standing-round.js" tsv > "$ar_file.$$" 2>/dev/null || { mv -f "$ar_file.$$" "${TMPDIR:-/tmp}/round-unread.$$" 2>/dev/null; return 0; }
  [ ! -f "$ar_file" ] || [ "$(grep '^unit:' "$ar_file")" = "$(grep '^unit:' "$ar_file.$$")" ] || cp "$ar_file" "${ar_file%.txt}.unpublished.txt" 2>/dev/null
  mv -f "$ar_file.$$" "$ar_file"
}

# started_at COMMENTS
# The epoch second the latest started round was published, from its comment's
# time (COMMENTS are "created_at<TAB>login<TAB>body" lines); nothing when no
# round was started or the time cannot be read.
started_at() {
  sa_iso=$(printf '%s\n' "$1" | tr -d '\r' | grep -F 'sipnship-proposal {"status":"started"' | tail -n 1 | cut -f1)
  [ -n "$sa_iso" ] || return 0
  date -u -d "$sa_iso" +%s 2>/dev/null || date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$sa_iso" +%s 2>/dev/null || true
}

# started_pr_holds COMMENTS OPEN_PRS TITLES
# For plan.sh: every issue of a started unit whose pull request is open is
# never proposed for dispatch. One "hold<TAB>NUMBER<TAB>TITLE<TAB>WHY" line
# per such issue (the shape of bundle-lib's hold_reasons, shown on an
# unnumbered line). TITLES is "NUMBER<TAB>TITLE" lines for the issues it
# knows; one it does not know prints with an empty title.
started_pr_holds() {
  started_units "$1" | awk -F'\t' -v open="$2" -v titles="$3" '
    BEGIN {
      n = split(open, a, "\n"); for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); if (a[i] != "") op[a[i]] = 1 }
      n = split(titles, a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); if (f[1] != "") tt[f[1]] = f[2] }
    }
    $1 != "" && ($1 in op) {
      m = split($2, is, " ")
      for (i = 1; i <= m; i++) if (!(is[i] in seen)) {
        seen[is[i]] = 1
        printf "hold\t%s\t%s\tIts pull request (#%s) is still open and its unit is running; no agent is started on it\n", is[i], tt[is[i]], $1
      }
    }'
}

# started_ready_holds COMMENTS OPEN_PRS FACTS SNAPSHOT
# started_pr_holds for the plan: only the Ready issues of the snapshot (the
# others are not proposed anyway), titles from the board FACTS, each issue once.
started_ready_holds() {
  started_pr_holds "$1" "$2" "$(printf '%s\n' "$3" | awk -F'\t' '$1 == "issue" { print $2 "\t" $3 }')" \
    | awk -F'\t' -v r="$(printf '%s\n' "$4" | awk -F'\t' '$1 == "issue" && $4 == "ready" { printf "%s ", $2 }')" '
      BEGIN { n = split(r, a, " "); for (i = 1; i <= n; i++) w[a[i]] = 1 }
      ($2 in w) && !seen[$2]++'
}

# checks_pending LINES
# LINES are a head commit's check runs, one "STATUS<TAB>CONCLUSION" each
# (GitHub's words). "yes" when any is not completed yet: the newest commit is
# still waiting on its checks, whatever an older commit did. Else "no".
checks_pending() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 != "" && $1 != "completed" { p = 1 } END { print (p ? "yes" : "no") }'
}
