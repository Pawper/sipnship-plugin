#!/bin/sh
# What bounds a round (specs/023-drive-on-work): the builder's limit, never the runners that happen to be free. An agent does
# not use a runner while it works; it needs one when it pushes, and a round's
# pull requests land as one batch. Pure helpers; sourced by plan.sh and the
# plugin's tests.

# round_slots PER_ROUND MAX_AGENTS
# How many units a round may start: the units a round takes, within the limit
# the builder set (maxAgents), never below one. The health note is a
# recommendation to restart and never changes this.
round_slots() {
  rs_n=$1; [ "$2" -lt "$rs_n" ] && rs_n=$2
  [ "$rs_n" -ge 1 ] || rs_n=1
  echo "$rs_n"
}

# agents_at_work UNITS: how many of the running units (running_units' lines with RUNNING_WITH_PR=yes,
# "ISSUES<TAB>AREAS<TAB>PR") still have an agent: the ones with no pull request. A bundle of any size is one.
agents_at_work() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 != "" && $3 == "" { n++ } END { print n + 0 }'
}

# round_limit ROUND LIMIT AT_WORK: ROUND's first dispatch lines up to what the limit leaves beside the agents at work;
# the rest become one "defer" line naming their issues. It runs after every other hold, so a unit held for something
# else never takes a place (#5849). A fix for a failure on main always stays.
round_limit() {
  printf '%s\n' "$1" | awk -v limit="$2" -v busy="${3:-0}" '
    function say() { if (n) print "defer " n " unit(s): the limit of " limit " agent" (limit == 1 ? "" : "s") " a round is reached (" list ")" }
    /^dispatch / {
      if (kept < limit - busy || index($0, "\tFirst: A fix for a failure on main")) { kept++; print; next }
      s = $0; sub(/\t.*/, "", s); sub(/^dispatch /, "", s); gsub(/ /, " #", s); n++; list = list (list == "" ? "" : ", ") "#" s; next
    }
    /^stop:/ { say(); said = 1; if (n && !kept && !other) print "stop: work is in flight; nothing to propose until it lands"; else print; next }
    !/^(hold |held |note: )/ && NF { other++ }
    { print }
    END { if (!said) say() }'
}

# place_every_ready ROUND FACTS: ROUND with a held line for each Ready issue of FACTS that no line names (a goal or a
# hold by its number, any line by "#N"), so none is silently left out of the round's note (#7121). The drive issue and
# the audit issue are never work.
place_every_ready() {
  printf '%s\n' "$1" | PER_FACTS=$2 awk -F'\t' "$(labels_awk)"'
    { line[NR] = $0
      if ($1 ~ /^[a-z][a-z-]* #?[0-9]/) { h = $1; gsub(/[^0-9]+/, " ", h); k = split(h, a, " "); for (i = 1; i <= k; i++) said[a[i]] = 1 }
      s = $0; while (match(s, /#[0-9]+/)) { said[substr(s, RSTART + 1, RLENGTH - 1)] = 1; s = substr(s, RSTART + RLENGTH) } }
    END {
      n = split(ENVIRON["PER_FACTS"], fl, "\n")
      for (i = 1; i <= n; i++) {
        sub(/\r$/, "", fl[i]); split(fl[i], f, "\t"); if (f[1] != "issue" || (f[2] in said)) continue
        label_facts(f[4]); if (st != "ready" || standing || red) continue
        add = add "hold " f[2] "\t" f[3] "\tThis look placed it in no round; the next look places it again\n"
      }
      for (i = 1; i <= NR; i++) { if (add != "" && !put && line[i] ~ /^stop:/) { printf "%s", add; put = 1 }; print line[i] }
      if (add != "" && !put) printf "%s", add
    }'
}

# round_ready ROUND: the units ready and free of conflict: the ones that start and the ones the limit left out.
round_ready() {
  printf '%s\n' "$1" | awk '/^dispatch / { n++ } /^defer [0-9]+ unit/ { n += $2 } END { print n + 0 }'
}

# sized_words READY STARTED LIMIT ONLINE UNREAD [AT_WORK]
# What bounded the round, in plain words, for the "sized:" line: how many
# units were ready and free of conflict, how many started, what held the
# rest (the limit). When no build machine is online it says
# checks wait and the round starts anyway; when GitHub could not be read for
# some pull requests, that they are left out this round.
sized_words() {
  sw_s="$1 ready unit$([ "$1" = 1 ] || echo s) free of conflict, $2 started"
  if [ "$1" -gt "$2" ] 2>/dev/null; then
    sw_s="$sw_s; the limit of $3 agents a round held $(( $1 - $2 ))"
    [ "${6:-0}" -gt 0 ] 2>/dev/null && sw_s="$sw_s, with $6 agent$([ "$6" = 1 ] || echo s) already at work"
  fi
  [ "$4" = 0 ] && sw_s="$sw_s; no build machine is online, so checks wait until one is"
  [ "${5:-0}" -gt 0 ] 2>/dev/null && sw_s="$sw_s; GitHub could not be read for $5 pull request$([ "$5" = 1 ] || echo s), left out this round"
  printf '%s\n' "$sw_s"
}
