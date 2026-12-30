#!/bin/sh
# Pure helpers for the drain's one retry of a red pull request. Loaded by
# scripts/ci/batch-lib.sh; nothing here calls git or gh.
#
# A new drain used to re-run every red pull request once more, so a rule
# check that failed on an unchanged commit was re-run by two drains and
# failed the same way both times. A re-run now needs a reason: something the
# check reads changed since the failed attempt, or the failure looks like
# infrastructure (a runner lost, a timeout, a file lock).

# body_mark TEXT: a short fingerprint of a pull request's title and body,
# the text the spec, delete, mock and private-names checks read live.
body_mark() {
  printf '%s' "$1" | cksum | cut -d ' ' -f1
}

# time_after A B: "yes" when the ISO time A is later than B, as GitHub
# writes them (2026-11-02T17:10:00Z); "no" when not or when either is empty.
time_after() {
  awk -v a="$1" -v b="$2" 'BEGIN { print (a != "" && b != "" && a > b) ? "yes" : "no" }'
}

# rule_step_failed JOBS: "yes" when a job failed on one of the "Fail when
# ..." rule checks, which read the commit and the pull request's text and
# so fail the same way again until one of them changes. JOBS is
# outside_cause's: "name<TAB>conclusion<TAB>failed step<TAB>text".
rule_step_failed() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' 'NF >= 3 && $3 ~ /^Fail when / { f = 1 } END { print f ? "yes" : "no" }'
}

# rule_failed_what JOBS: which rule check failed, in the check's own words:
# "a change grows a source file past its size limit", then its first line of
# text in brackets when the job kept one worth reading. Nothing when no rule
# check failed. JOBS as rule_step_failed reads them.
rule_failed_what() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    NF >= 3 && $3 ~ /^Fail when / {
      s = $3; sub(/^Fail when /, "", s); t = $4
      if (t ~ /[Cc]ancel+ed/) t = ""
      gsub(/^[ ]+|[ ]+$/, "", t); if (length(t) > 140) t = substr(t, 1, 140)
      print s (t != "" ? " (" t ")" : ""); exit
    }'
}

# run_left_to_line JOBS: "yes" when a run's "classify" or "checks" job was
# skipped, which is the switch leaving its checks to SipNShip's line (spec
# 009). That run is not a failed check: re-running it would start nothing (a
# re-run of failed jobs does not start skipped ones), so the drain leaves it
# alone and the line runs the checks or hands them back. JOBS as
# rule_step_failed reads them: "name<TAB>conclusion<TAB>failed step<TAB>text".
run_left_to_line() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '($1 == "classify" || $1 == "checks") && tolower($2) == "skipped" { f = 1 } END { print f ? "yes" : "no" }'
}

# run_unfinished JOBS [SUMMARY]: "yes" when the run did not finish and no job
# failed in its own right: every job but the summary job passed, was skipped
# or was cancelled, and the summary job failed or a job was cancelled. That
# is a run that never got to say, not a failed check or a failed test.
run_unfinished() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v sum="${2:-CI passed}" '
    NF == 0 { next }
    { c = tolower($2) }
    $1 == sum { if (c == "failure" || c == "cancelled" || c == "canceled") u = 1; next }
    c == "failure" { bad = 1; next }
    ($3 != "") && (c == "cancelled" || c == "canceled") { bad = 1; next }
    c == "cancelled" || c == "canceled" { u = 1 }
    END { print (u && !bad) ? "yes" : "no" }'
}

# runner_went_away JOBS [SUMMARY]: "yes" when every job that did not pass
# was ended from outside: it failed with no step of its own marked failed (a
# machine restart or a lost runner leaves the job "failure" with the running
# step never finished) or was cancelled, and at least one was of the first
# kind. A failed test names its step, so it is never this. The summary job
# is not read.
runner_went_away() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v sum="${2:-CI passed}" '
    NF == 0 || $1 == sum { next }
    {
      c = tolower($2)
      if (c == "" || c == "success" || c == "skipped" || c == "neutral") next
      if ($3 != "") { bad = 1; next }
      if (c == "failure" || c == "timed_out") gone = 1
      else if (c != "cancelled" && c != "canceled") bad = 1
    }
    END { print (gone && !bad) ? "yes" : "no" }'
}

# rerun_seen RECORDS HEAD [MARK]
# RECORDS is the drain's own record of past re-runs, "head<TAB>mark" per
# line. Print "same" when HEAD was re-run or looked at with this MARK,
# "text" when it was with another mark, and "new" when never.
rerun_seen() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v h="$2" -v m="$3" '
    $1 == h { if ($2 == m) same = 1; else other = 1 }
    END { print same ? "same" : (other ? "text" : "new") }'
}

# red_rerun JOBS RECORDS HEAD MARK PR_NEWER
# Whether the drain re-runs the failed jobs of a red pull request. JOBS as
# outside_cause reads them; PR_NEWER is "yes" when the pull request was
# edited after the failed run ended. Prints "rerun WHY" or "skip WHY":
#   infrastructure (outside_cause names one)        rerun, always, unless a
#                                                   rule check failed: that
#                                                   fails again until
#                                                   something it reads moves
#   this head and text already re-run or looked at  skip: nothing changed
#   this head's text changed since the last look    rerun
#   first look, a rule check failed                 rerun only when the
#                                                   pull request was edited
#                                                   since the run
#   first look, anything else                       rerun once, a test may
#                                                   have flaked
red_rerun() {
  if [ "$(run_left_to_line "$1")" = yes ]; then echo "skip its checks were left to SipNShip's line, which runs them or gives them back"; return; fi
  rr_rule=$(rule_step_failed "$1")
  if [ "$rr_rule" = no ] && [ "$(run_unfinished "$1" "${QUEUE_SUMMARY_CHECK:-CI passed}")" = yes ]; then
    case $(rerun_seen "$2" "$3" "$4") in
      new) echo "rerun the run did not finish, so it is run once more" ;;
      *) echo "skip the run did not finish and was run once more already" ;;
    esac
    return
  fi
  # A job whose runner went away mid-step is not a failed test: run once more, like a cancelled one.
  if [ "$rr_rule" = no ] && [ "$(runner_went_away "$1" "${QUEUE_SUMMARY_CHECK:-CI passed}")" = yes ]; then
    case $(rerun_seen "$2" "$3" "$4") in
      new) echo "rerun a runner went away mid-step, so the job is run once more" ;;
      *) echo "skip a runner went away mid-step and the job was run once more already" ;;
    esac
    return
  fi
  rr_cause=""
  if [ "$rr_rule" = no ]; then rr_cause=$(outside_cause "$1" "${QUEUE_SUMMARY_CHECK:-CI passed}"); fi
  if [ -n "$rr_cause" ]; then echo "rerun $rr_cause"; return; fi
  case $(rerun_seen "$2" "$3" "$4") in
    same) echo "skip nothing it reads has changed since the last attempt"; return ;;
    text) echo "rerun the pull request's text changed since the last attempt"; return ;;
  esac
  if [ "$rr_rule" = yes ]; then
    if [ "$5" = yes ]; then echo "rerun the pull request was edited since the failed run"
    else echo "skip a rule check failed: $(rule_failed_what "$1"); nothing it reads has changed"; fi
    return
  fi
  echo "rerun one retry of a failure on a new commit"
}

# rerun_marks COMMENTS: the "head<TAB>mark" lines a pull request's comments
# carry from earlier drains. The record lives on the pull request, because
# a drain on a runner starts with nothing remembered.
rerun_marks() {
  printf '%s\n' "$1" | tr -d '\r' | sed -n 's/.*<!-- merge-queue:rerun \([0-9a-fA-F]*\) \([0-9]*\) -->.*/\1\t\2/p'
}

# pr_rerun_note CALL HEAD MARK: the comment a drain leaves when it decides:
# what it did, why, and the hidden mark rerun_marks reads back.
pr_rerun_note() {
  rn_what="Re-running the failed jobs of this pull request's newest run"
  case "$1" in skip\ *) rn_what="Not re-running this pull request's failed jobs" ;; esac
  printf '%s: %s.\n\n<!-- merge-queue:rerun %s %s -->\n' "$rn_what" "${1#* }" "$2" "$3"
}

# red_behind_pick ROWS: the one red change to bring up to main this round (#5052). ROWS is one red change a line,
# "pr<TAB>behind(yes|no)<TAB>main epoch<TAB>red run epoch<TAB>marked<TAB>main sha<TAB>held(yes|no)": MAIN EPOCH is
# when main's newest landing was made, RED RUN EPOCH when the change's newest red run ended, MARKED the main commit
# an earlier drain already brought it up to ("-" for none). A change is picked when it is behind main, main landed
# after its red run (so the red may be one main has since fixed), it was not already brought up to this very
# landing, and it is not held or paused. Only the first, in number order: one at a time, so the machines are not
# filled with re-runs. Pure.
red_behind_pick() {
  printf '%s\n' "$1" | tr -d '\r' | sort -n | awk -F'\t' 'NF >= 7 && $2 == "yes" && $7 != "yes" && $3 + 0 > $4 + 0 && $5 != $6 { print $1; exit }'
}

# red_behind_marks COMMENTS: the main commits a pull request's comments say it was already brought up to.
red_behind_marks() {
  printf '%s\n' "$1" | tr -d '\r' | sed -n 's/.*<!-- merge-queue:brought-up \([0-9a-fA-F]*\) -->.*/\1/p'
}

# red_behind_note MAINSHA [OWN HEAD PARTS]: the comment left when a red change is brought up to main, with the hidden
# mark; with PARTS, what failed on HEAD while the change's newest commit of its own was OWN (red_own reads it back).
red_behind_note() {
  printf 'Main has landed a change since this pull request last ran red, so it was brought up to main and its checks start again.\n\n<!-- merge-queue:brought-up %s -->\n' "$1"
  [ -z "${4:-}" ] || printf '<!-- merge-queue:red-parts %s %s %s -->\n' "$2" "$3" "$4"
}

# red_parts_of STATUSES CHECKS [SUMMARY]: what failed on a commit, as one comma-separated list, each name once, sorted.
# STATUSES is "context<TAB>state", newest first: a part the line ran says "CI part: NAME", and only its newest word
# counts ("error" is a part that never ran, not a failure). CHECKS is check_lines' "name<TAB>outcome..."; the summary
# job is not a part. Pure.
red_parts_of() {
  { printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' 'index($1, "CI part: ") == 1 && !seen[$1]++ && $2 == "failure" { print substr($1, 10) }'
    printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v sum="${3:-CI passed}" 'NF >= 2 && $1 != sum && tolower($2) ~ /failure|timed_out|startup_failure/ { print $1 }'
  } | LC_ALL=C sort -u | awk '{ printf "%s%s", (n++ ? "," : ""), $0 }'
}

# red_part_marks COMMENTS: "OWN<TAB>HEAD<TAB>PARTS" for each bring-up a pull request's comments record.
red_part_marks() {
  printf '%s\n' "$1" | tr -d '\r' | sed -n 's/.*<!-- merge-queue:red-parts \([0-9a-fA-F]*\) \([0-9a-fA-F]*\) \(.*\) -->.*/\1\t\2\t\3/p'
}

# red_own MARKS HEAD OWN PARTS: "yes" when the red on HEAD is the change's own: it was already brought up to main with
# these same commits of its own (OWN, the newest) and every part failing now had failed before that, on an earlier
# head. Bringing main in again cannot help until it has a new commit. A part that had not failed before, or nothing
# read, is "no": main may be the cause. Pure.
red_own() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v head="$2" -v own="$3" -v parts="$4" '
    own != "" && $1 == own && $2 != head { m = split($3, a, ","); for (i = 1; i <= m; i++) seen[a[i]] = 1; marked = 1 }
    END { k = split(parts, p, ","); r = (marked && k > 0); for (i = 1; i <= k; i++) if (!(p[i] in seen)) r = 0; print r ? "yes" : "no" }'
}

# red_own_note OWN PARTS: said once when a red change is the change's own. Its mark is what the drive's look reads, so
# a fix is owed whether or not the change's checks are running again (scripts/drive/own-push-lib.sh).
red_own_note() {
  printf 'The same checks failed again after main was brought in (%s), so the failure is this change'\''s own. It is not brought up to main again until it has a new commit, and it is owed a fix.\n\n<!-- merge-queue:own-red %s -->\n' "$(printf '%s' "$2" | sed 's/,/, /g')" "$1"
}
