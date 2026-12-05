#!/bin/sh
# One part of a change's checks, and its sign-off (spec 009, "The line for
# runners"). Sourced by scripts/ci/dispatched-run.sh; functions only.
#
# The runner line sends one run for each part a change needs, side by side on
# free machines. Each says its result on the head commit under a name of its
# own, "CI part: NAME", never "CI passed". The quick checks' run is sent
# first, and before it runs them it says there every other part the change
# needs (pending, naming no run) and how many parts there are in all, so the
# line learns what to send from the commit itself. The part "signoff" works
# out again, from the same trusted rules, what the change needs, reads each
# part's result on the head, and reports "CI passed": success only when
# every needed part passed there in a run of this repository; otherwise a
# failure naming the parts that failed, did not finish or never ran.

# part_count LIST: how many parts a list names. Pure.
part_count() {
  set -f
  # shellcheck disable=SC2086
  set -- $1
  set +f
  echo "$#"
}

# part_in_all LIST: " (N parts in all)", the count the line reads. Pure.
part_in_all() {
  pia_n=$(part_count "$1")
  if [ "$pia_n" = 1 ]; then echo " (1 part in all)"; else echo " ($pia_n parts in all)"; fi
}

# part_announce SHA LIST: each part of LIST but the quick checks with no word
# on SHA yet is said there as pending, naming no run, so a word a part's own
# run already gave is never written over. 1 when the words on SHA could not
# be read or one could not be posted.
part_announce() {
  pa_have=$(gh api "repos/{owner}/{repo}/commits/$1/status?per_page=100" --jq '.statuses[] | .context') || return 1
  for pa_part in $2; do
    [ "$pa_part" != checks ] || continue
    if printf '%s\n' "$pa_have" | tr -d '\r' | grep -qxF "CI part: $pa_part"; then continue; fi
    gh api "repos/{owner}/{repo}/statuses/$1" -f state=pending -f context="CI part: $pa_part" -f description="Waiting for a machine in line" >/dev/null || return 1
  done
  return 0
}

# The word of a part's run that found its part not needed by the change.
# It is a success, so the commit reads calmly, but the sign-off counts it as
# never run: a part the sign-off needs was then never run on this head.
part_not_needed="Not needed by this change, so nothing was run."

# signoff_verdict LIST STATES RUNS [BASE BRANCH]: the sign-off's word, as
# "STATE<TAB>DESCRIPTION". STATES is the newest word of each name on the head,
# one "NAME<TAB>STATE<TAB>ADDRESS<TAB>DESCRIPTION" a line; a part's word
# counts only from a run whose address starts with RUNS (this repository's
# runs; any, when RUNS is empty), and a success that ran nothing counts as
# never run. With BASE, a pass counts only when its address says it was
# proved against that commit of BRANCH, as every part of one sending is.
# Success only when every part of LIST passed. Pure.
signoff_verdict() {
  sv_passed=""; sv_failed=""; sv_unfinished=""; sv_never=""; sv_other=""
  for sv_part in $1; do
    sv_line=$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v c="CI part: $sv_part" '$1 == c { print; exit }')
    sv_state=$(printf '%s\n' "$sv_line" | cut -f2)
    sv_url=$(printf '%s\n' "$sv_line" | cut -f3)
    if [ -n "$3" ]; then case "$sv_url" in "$3"*) ;; *) sv_state="" ;; esac; fi
    if [ "$sv_state" = success ] && [ "$(printf '%s\n' "$sv_line" | cut -f4)" = "$part_not_needed" ]; then sv_state=""; fi
    if [ "$sv_state" = success ] && [ -n "${4:-}" ]; then case "$sv_url" in *"#on-$4") ;; *) sv_state=other ;; esac; fi
    case "$sv_state" in
      success) sv_passed="$sv_passed $sv_part" ;;
      failure) sv_failed="$sv_failed $sv_part" ;;
      error) sv_unfinished="$sv_unfinished $sv_part" ;;
      other) sv_other="$sv_other $sv_part" ;;
      *) sv_never="$sv_never $sv_part" ;;
    esac
  done
  if [ -z "$sv_failed$sv_unfinished$sv_never$sv_other" ]; then
    printf 'success\tPassed:%s.\n' "$sv_passed"
    return 0
  fi
  printf 'failure\t%s%s%s%sPassed:%s.\n' "${sv_failed:+Failed:$sv_failed. }" "${sv_unfinished:+Did not finish:$sv_unfinished. }" "${sv_never:+Never ran:$sv_never. }" "${sv_other:+Checked against another version of ${5:-the base}:$sv_other. }" "${sv_passed:- none}"
}

# part_waiting LIST STATES: the parts of LIST whose newest word on the head is
# still only the quick checks' "waiting" (pending, naming no run), one a
# line. Pure.
part_waiting() {
  for pw_part in $1; do
    printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v c="CI part: $pw_part" '$1 == c { if ($2 == "pending" && $3 == "") found = 1; exit } END { exit !found }' && echo "$pw_part"
  done
  return 0
}

# part_unrun SHA LIST: each part of LIST is said on SHA as not run, so a
# part held after another failed never keeps saying it waits for a machine.
# Best effort: a word that cannot be posted changes nothing else.
part_unrun() {
  pu_word="Not run: this change's checks ended without it"
  for pu_part in $2; do
    if [ -n "${run_url:-}" ]; then
      gh api "repos/{owner}/{repo}/statuses/$1" -f state=error -f context="CI part: $pu_part" -f description="$pu_word" -f target_url="$run_url" >/dev/null 2>&1 || :
    else
      gh api "repos/{owner}/{repo}/statuses/$1" -f state=error -f context="CI part: $pu_part" -f description="$pu_word" >/dev/null 2>&1 || :
    fi
  done
  return 0
}

# part_plan: in a run of one part ($one), once what the change needs
# ($needed) is worked out on the merge. The sign-off reads every part's
# result and ends the run with its word; a part this change does not need
# passes with nothing run; the quick checks first say every other part on
# the commit, with the count. Uses dispatched-run.sh's own say, post and
# verdict, and its sha, run_url, base, base_ref and inall.
part_plan() {
  if [ "$one" = signoff ]; then
    pp_states=$(gh api "repos/{owner}/{repo}/commits/$sha/status?per_page=100" --jq '.statuses[] | [.context, .state, (.target_url // ""), (.description // "")] | @tsv') ||
      verdict error "Could not read the result of each part; run it again." 1
    pp_word=$(signoff_verdict "$needed" "$pp_states" "${run_url:+${run_url%/actions/runs/*}/actions/runs/}" "${base:-}" "${base_ref:-}")
    pp_state=$(printf '%s\n' "$pp_word" | cut -f1)
    pp_code=1
    [ "$pp_state" != success ] || pp_code=0
    [ "$pp_state" = success ] || part_unrun "$sha" "$(part_waiting "$needed" "$pp_states")"
    verdict "$pp_state" "$(printf '%s\n' "$pp_word" | cut -f2-)" "$pp_code"
  fi
  case " $needed " in
    *" $one "*) ;;
    *) verdict success "$part_not_needed" 0 ;;
  esac
  [ "$one" = checks ] || return 0
  part_announce "$sha" "$needed" || verdict error "Could not say on the commit which parts this change needs; run it again." 1
  inall=$(part_in_all "$needed")
  post pending "Running the quick checks$inall" || verdict error "Could not say on the commit which parts this change needs; run it again." 1
  return 0
}
