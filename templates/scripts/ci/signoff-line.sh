#!/bin/sh
# The sign-off's hand-over to SipNShip's line (spec 009, "The line for
# runners"). While the line's switch is on, a change's own run skips its
# checks. GitHub requires the check run named "CI passed" and, under the same
# name, the commit status the line writes. A sign-off that failed on purpose
# left every change blocked for anyone who is not an administrator; instead it
# hands over: it writes a waiting status under the same name and passes, so
# the line's result decides, and GitHub holds the merge while that status is
# waiting or failed and lets it through when it is green.
#
#   signoff-line.sh wait SHA     writes the waiting status when the head has
#                                no "CI passed" status yet (never over the
#                                line's own word, which may already be there)
#   signoff-line.sh settle SHA [failed]
#                                in a run that really ran its checks, writes
#                                the run's own result (a pass, or with "failed"
#                                a failure) over a waiting status (the switch
#                                went off and the checks were run again), and
#                                touches nothing else, so no waiting result is
#                                left behind
#
# Needs GH_TOKEN with permission to write commit statuses. Both exit 0 when
# there is nothing to do and 1 when the status could not be written.

context="CI passed"
waiting="Waiting for SipNShip's line to check this change"

# signoff_newest_status SHA: "STATE<TAB>DESCRIPTION" of the newest "CI passed" status; nothing when none.
signoff_newest_status() {
  gh api "repos/{owner}/{repo}/commits/$1/statuses?per_page=100" --jq '[.[] | select(.context == "CI passed")][0] | select(. != null) | [.state, (.description // "")] | @tsv' 2>/dev/null | tr -d '\r'
}

# signoff_write SHA STATE DESCRIPTION
signoff_write() {
  gh api "repos/{owner}/{repo}/statuses/$1" -f state="$2" -f context="$context" -f description="$3" >/dev/null
}

mode=${1:-}; sha=${2:-}
case "$sha" in ''|*[!0-9a-f]*) echo "signoff-line: a commit's full id is needed." >&2; exit 2 ;; esac
newest=$(signoff_newest_status "$sha")
case "$mode" in
  wait)
    if [ -z "$newest" ]; then
      signoff_write "$sha" pending "$waiting" || { echo "signoff-line: could not write the waiting status on $sha." >&2; exit 1; }
      echo "Its checks are left to SipNShip's line, which runs them; the change waits for the line's result."
    else
      echo "The line has already said its word on this commit; it stands."
    fi ;;
  settle)
    case "$newest" in
      "pending	Waiting for SipNShip's line"*) # the plain words, or a paused change's (queue/pause.sh)
        if [ "${3:-}" = failed ]; then st=failure; why="Failed: a check in this run failed."; else st=success; why="Every check that ran is green."; fi
        signoff_write "$sha" "$st" "$why" || { echo "signoff-line: could not write the result on $sha." >&2; exit 1; }
        echo "The checks ran in this run, so its own result replaces the waiting one." ;;
    esac ;;
  *) echo "signoff-line: say wait or settle." >&2; exit 2 ;;
esac
