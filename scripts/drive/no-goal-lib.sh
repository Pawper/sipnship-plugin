#!/bin/sh
# What a look says when the proposed round has no goal to approve (#6287): with every ready issue held, nobody's reply
# approved nothing, there was nothing to approve. Sourced by approval.sh; functions only, pure.

# held_count PLAN COMMENTS
# How many ready issues the plan holds back: the count in its own stall line, else its hold lines, else the issues the
# newest proposed round on the drive issue lists as held (COMMENTS are approval.sh's rows, one comment a line).
held_count() {
  hc_n=$(printf '%s\n' "$1" | tr -d '\r' | sed -n 's/^stall: every ready issue is held (\([0-9][0-9]*\)).*/\1/p' | tail -n 1)
  [ -n "$hc_n" ] || hc_n=$(printf '%s\n' "$1" | grep -c '^hold ')
  [ "$hc_n" != 0 ] || hc_n=$(printf '%s\n' "$2" | awk '
    index($0, "sipnship-proposal {\"status\":\"proposed\"") { last = $0 }
    END {
      n = 0
      if (sub(/.*"held":/, "", last)) while (match(last, /"issues":\[[0-9, ]*\]/)) {
        n += split(substr(last, RSTART + 10, RLENGTH - 11), a, ",")
        last = substr(last, RSTART + RLENGTH)
      }
      print n
    }')
  printf '%s\n' "$hc_n"
}

# no_goal_line HELD
# The look's last line for a proposal with no goal in it.
no_goal_line() {
  if [ "$1" != 0 ]; then echo "nothing: every ready issue is waiting on something ($1 held), so there is no goal to start"
  else echo "nothing: the proposed round has no goal in it, so there is nothing to start"; fi
}

# no_proposal_line ISSUE PLAN COMMENTS
# The line when the drive issue holds no proposal to read: a round with everything held publishes no goal at all, so
# it says what that is waiting on, not that nothing was proposed.
no_proposal_line() {
  np_held=$(held_count "$2" "$3")
  if [ "$np_held" != 0 ]; then no_goal_line "$np_held"; else echo "nothing: no proposal on issue $1 yet"; fi
}
