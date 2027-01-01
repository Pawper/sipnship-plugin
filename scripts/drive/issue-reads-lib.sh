#!/bin/sh
# The plan's gh (#1794, #3876): every call bounded, and a plain read of one issue's comments or events kept
# for the next look while the issue is unchanged. Sourced by plan.sh, which calls issue_reads_start once the
# board is read.
#
# Why keep them: a look reads the comments of every issue that may hold an answer, an ask or a note of what
# is left, one call each, and on a board of 150 issues that was forty or more calls, half a minute of a
# 150-second plan, though few issues change between two looks twenty minutes apart. A kept answer is used
# only while the board gives the issue the same last update it had when the answer was read (a new comment,
# label or edit moves it), and for at most IR_KEEP_SECONDS (1800) whatever the board says, so nothing read
# here is older than half an hour. Anything else goes to GitHub as before.

ir_dir=""; ir_map=""; ir_now=0; ir_late_at=""; ir_must=""

# plan_gh_run ARGS...: the real gh, stopped after PLAN_GH_SECONDS (120) and named on the error stream when it
# is, so a read that hangs is read as not known; and never past ten seconds before the plan's own bound
# (plan_time_left), so a call begun just before the late mark cannot carry the plan past it (#3876).
# Fd 8 is the plan's own error stream, kept here: most reads are made with 2>/dev/null, and a cut one must still be named.
exec 8>&2
plan_gh_bin=$(command -v gh 2>/dev/null)
plan_gh_run() {
  if [ -n "$plan_gh_bin" ] && command -v timeout >/dev/null 2>&1; then
    # A read has a few seconds (PLAN_READ_SECONDS, 15): past them it is read as not known, as a failed one is, and every
    # caller takes the safe side of that (a run not known to have ended still runs, so its claim is kept). One slow read
    # held a whole look (17.6 s for one run's status, #5997). A write keeps the long bound, and claim.sh, which reads at
    # the moment of claiming, is another process with the plain gh.
    pgr_t=${PLAN_GH_SECONDS:-120}
    pgr_read=${PLAN_READ_SECONDS:-15}; case " $* " in *" --paginate "*) [ "$pgr_read" -ge 30 ] || pgr_read=30 ;; esac  # many pages, many calls
    [ "${1:-}" != api ] || ir_is_write "$@" || [ "$pgr_t" -le "$pgr_read" ] || pgr_t=$pgr_read
    case "${PLAN_SECONDS:-}" in ''|*[!0-9]*) ;; *)
      if [ -z "${ir_must:-}" ] && command -v plan_tick >/dev/null 2>&1; then  # a read a start needs keeps its ordinary time (#7215)
        plan_tick; pgr_left=$((PLAN_SECONDS - plan_el - 10)); [ "$pgr_left" -ge 5 ] || pgr_left=5; [ "$pgr_left" -ge "$pgr_t" ] || pgr_t=$pgr_left
      fi ;;
    esac
    timeout "$pgr_t" "$plan_gh_bin" "$@"; pgr_rc=$?
    [ "$pgr_rc" -ne 124 ] || echo "plan: a GitHub call (gh $(printf '%s' "$*" | cut -c1-80)) did not answer in $pgr_t seconds and was stopped" >&8
    return "$pgr_rc"
  fi
  command gh "$@"
}

# gh ARGS...: the plan's own gh; a kept read when one stands, else the real one (kept when it is such a read).
if [ -n "$plan_gh_bin" ]; then
  gh() {
    # One issue's comments, when they fit one page, are asked for the one way every script of a wake asks (#5877).
    if ir_one_page "$@"; then
      irp_n=$#
      while [ "$irp_n" -gt 0 ]; do
        irp_a=$1; shift; irp_n=$((irp_n - 1))
        case "$irp_a" in --paginate) continue ;; "repos/{owner}/{repo}/issues/"*"/comments?per_page=100") irp_a="$irp_a&page=1" ;; esac
        set -- "$@" "$irp_a"
      done
    fi
    issue_read_kept "$@" && return 0
    # Past the plan's late mark a read is not made: it is read as not known, as a failed call is, so a slow look still
    # publishes what it has inside its bound (#3876). A write always goes.
    [ -z "$ir_late_at" ] || plan_tick
    if [ -n "$ir_late_at" ] && [ "$plan_el" -ge "$ir_late_at" ] && ! ir_is_write "$@"; then : > "$ir_dir/late.$$" 2>/dev/null; return 1; fi
    ! ir_shared_list "$@" || set -- "$@" --cache 60s
    if [ -z "$ir_key" ]; then issue_reads_forget "$@"; plan_gh_run "$@"; return $?; fi
    # This process's own file, so two plans in one folder never hand each other a half-written answer.
    ir_tmp="$ir_f.new.$$"
    : > "$ir_tmp" 2>/dev/null || { plan_gh_run "$@"; return $?; }
    plan_gh_run "$@" > "$ir_tmp"; ir_rc=$?
    cat "$ir_tmp"
    if [ "$ir_rc" -eq 0 ] && mv -f "$ir_tmp" "$ir_f" 2>/dev/null; then
      printf '%s\t%s\n' "$ir_upd" "$ir_now" > "$ir_f.at" 2>/dev/null
    else rm -f "$ir_tmp" 2>/dev/null; fi
    return "$ir_rc"
  }
fi

# plan_open_threads
# One list of the open issues and pull requests, the one the owed-fix search reads just before in a wake, so it costs the
# wake nothing more: COMMENT_COUNTS ("NUMBER<TAB>COUNT" a line, read by comments_page and ir_one_page) and PLAN_WAITING
# (the numbers of the issues waiting on the builder, space separated, #5901). Both are empty when it cannot be read.
plan_open_threads() {
  pot=$(gh api --paginate "repos/{owner}/{repo}/issues?state=open&per_page=100" --jq '.[] | "\(.number)\t\(.comments)\t\(if .pull_request == null and ([.labels[].name | ascii_downcase | test("^state: ?waiting-on-owner$")] | any) then "waiting" else "" end)"' 2>/dev/null | tr -d '\r')
  COMMENT_COUNTS=$pot
  PLAN_WAITING=$(printf '%s\n' "$pot" | awk -F'\t' '$3 == "waiting" { printf "%s ", $1 }')
}

# ir_one_page ARGS...: success when ARGS are a plain read of one issue's comments, a hundred a page, that one page
# answers: asked without --paginate, or with it where the issue is known to have at most 90 comments (room for those
# posted since the count). A read of every page is never asked "only if it changed" (look-across-lib.sh), and the same
# page named with and without its number is read twice in a wake, so the plan names it one way (#5877).
ir_one_page() {
  [ "${1:-}" = api ] || return 1
  iop_u=""; iop_all=no
  for iop_a in "$@"; do
    case "$iop_a" in
      -X|--method|-f|-F|--field|--raw-field|--input|--include|-i|-H|--header|--cache) return 1 ;;
      --paginate) iop_all=yes ;;
      "repos/{owner}/{repo}/issues/"*"/comments?per_page=100") iop_u=$iop_a ;;
    esac
  done
  [ -n "$iop_u" ] || return 1
  [ "$iop_all" = yes ] || return 0
  iop_n=${iop_u#"repos/{owner}/{repo}/issues/"}; iop_n=${iop_n%%/*}
  iop_c=$(printf '%s\n' "${COMMENT_COUNTS:-}" | awk -F'\t' -v n="$iop_n" '$1 == n { print $2; exit }')
  case "$iop_c" in ''|*[!0-9]*) return 1 ;; esac
  [ "$iop_c" -le 90 ]
}

# ir_is_write ARGS...: success when ARGS write (a method other than GET, a field or an input without -X GET, a GraphQL
# mutation); irf_u is left as the first repos/ path named.
ir_is_write() {
  irf_w=no; irf_u=""; irf_prev=""
  for irf_a in "$@"; do
    case "$irf_prev" in -X|--method) case "$irf_a" in GET|get) irf_w=get ;; *) irf_w=yes ;; esac ;; esac
    case "$irf_a" in --input|-f|-F|--field|--raw-field) [ "$irf_w" = get ] || [ "${2:-}" = graphql ] || irf_w=yes ;; *mutation*) [ "${2:-}" != graphql ] || irf_w=yes ;; repos/*) [ -n "$irf_u" ] || irf_u=$irf_a ;; esac
    irf_prev=$irf_a
  done
  [ "$irf_w" = yes ]
}

# ir_shared_list ARGS...: success for a plain read of a whole list that several steps of one plan each filter their own
# way: the comments since a time, the open pull requests, the open issues. It is asked once and gh filters its kept
# answer for the others (#7187), until the plan writes something. Starts no process.
ir_shared_list() {
  [ -n "$ir_dir" ] && [ "${1:-}" = api ] && [ ! -f "$ir_dir/wrote.$$" ] || return 1
  isl=no
  for isl_a in "$@"; do
    case "$isl_a" in
      -X|--method|-f|-F|--field|--raw-field|--input|-i|--include|-H|--header|--cache|"repos/"*"sort="*) return 1 ;;
      "repos/{owner}/{repo}/issues/comments?since="*"&per_page=100"|"repos/{owner}/{repo}/pulls?state=open&per_page=100"|"repos/{owner}/{repo}/issues?state=open&per_page=100") isl=yes ;;
    esac
  done
  [ "$isl" = yes ]
}

# issue_reads_forget ARGS...: a call that writes to one issue (a comment, a label) drops what is kept of it, so a read
# later in the same look asks GitHub again.
issue_reads_forget() {
  [ -n "$ir_dir" ] && [ "${1:-}" = api ] || return 0
  ir_is_write "$@" || return 0
  : > "$ir_dir/wrote.$$" 2>/dev/null  # after a write, this look's lists are asked again
  case "$irf_u" in "repos/{owner}/{repo}/issues/"[0-9]*) ;; *) return 0 ;; esac
  irf_n=${irf_u#"repos/{owner}/{repo}/issues/"}; irf_n=${irf_n%%/*}
  case "$irf_n" in ''|*[!0-9]*) return 0 ;; esac
  rm -f "$ir_dir/$irf_n-"* 2>/dev/null
  return 0
}

# issue_reads_start FACTS DIR: from here on, such reads are kept in DIR, each with the issue's last update as
# FACTS (board-now.sh's lines) give it. Entries a day old go.
issue_reads_start() {
  [ "${ISSUE_READS:-on}" != off ] || return 0
  mkdir -p "$2" 2>/dev/null || return 0
  ir_dir=$2; ir_now=$(date +%s)
  ir_map=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "issue" && $5 != "" { printf "\n%s\t%s", $2, $5 } END { print "" }')
  find "$ir_dir" -type f -mtime +1 -exec rm -f {} + 2>/dev/null
  rm -f "$ir_dir/late.$$" "$ir_dir/wrote.$$" 2>/dev/null  # this plan's own marker: two plans in one folder never read each other's
  ir_late_at=""; ! command -v plan_late_at >/dev/null 2>&1 || ir_late_at=$(plan_late_at)  # the late mark, plan-bound-lib.sh
  return 0
}

# issue_reads_late: "yes" when a read was left unmade past the late mark in this look.
issue_reads_late() {
  if [ -n "$ir_dir" ] && [ -f "$ir_dir/late.$$" ]; then echo yes; else echo no; fi
}

# issue_reads_know N...: the last updates of the issues the board did not give (an older issue a held pull request
# closes, say), in one GraphQL read, so their threads are kept too. Nothing is learned when the read fails.
issue_reads_know() {
  [ -n "$ir_dir" ] || return 0
  irk_q=""; for irk_n in "$@"; do
    case "$irk_n" in ''|*[!0-9]*) continue ;; esac
    case "$ir_map$irk_q" in *"
$irk_n	"*|*" i$irk_n: "*) continue ;; esac
    irk_q="$irk_q i$irk_n: issueOrPullRequest(number: $irk_n) { ... on Issue { number updatedAt } ... on PullRequest { number updatedAt } }"
  done
  [ -n "$irk_q" ] || return 0
  irk_more=$(gh api graphql -F owner='{owner}' -F name='{repo}' -f query="query(\$owner:String!,\$name:String!){repository(owner:\$owner,name:\$name){$irk_q}}" \
    --jq '.data.repository | to_entries[] | .value | select(. != null and .number != null) | [(.number | tostring), .updatedAt] | @tsv' 2>/dev/null | tr -d '\r')
  [ -z "$irk_more" ] || ir_map="$ir_map
$irk_more
"
  return 0
}

# issue_read_kept ARGS...: success, with the kept answer printed, when ARGS are a plain read of one issue's
# comments or events and an answer kept for that issue's present last update stands. Sets ir_key, ir_f and
# ir_upd for the gh above to keep a fresh answer; ir_key is empty for any other call.
issue_read_kept() {
  ir_key=""
  [ -n "$ir_dir" ] && [ "${1:-}" = api ] || return 1
  ir_u=""; for ir_a in "$@"; do case "$ir_a" in -X|--method|-f|-F|--field|--raw-field|--input|-i|--include|-H|--header|--cache) return 1 ;; repos/*) [ -n "$ir_u" ] || ir_u=$ir_a ;; esac; done
  case "$ir_u" in "repos/{owner}/{repo}/issues/"*"/comments"*|"repos/{owner}/{repo}/issues/"*"/events"*) ;; *) return 1 ;; esac
  ir_n=${ir_u#"repos/{owner}/{repo}/issues/"}; ir_n=${ir_n%%/*}
  case "$ir_n" in ''|*[!0-9]*) return 1 ;; esac
  case "$ir_map" in *"
$ir_n	"*) ;; *) return 1 ;; esac
  ir_upd=${ir_map#*"
$ir_n	"}; ir_upd=${ir_upd%%"
"*}
  ir_key=$(printf '%s\037' "$@" | cksum | tr -d ' \t'); ir_f="$ir_dir/$ir_n-$ir_key"
  [ -f "$ir_f" ] && [ -f "$ir_f.at" ] || return 1
  IFS='	' read -r ir_was ir_at < "$ir_f.at" || return 1
  [ "$ir_was" = "$ir_upd" ] || return 1
  case "$ir_at" in ''|*[!0-9]*) return 1 ;; esac
  [ $((ir_now - ir_at)) -le "${IR_KEEP_SECONDS:-1800}" ] || return 1
  cat "$ir_f"
}
