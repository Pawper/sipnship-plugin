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
#
# After a fix (spec 009 rule 2), a test part that passed on the commit before,
# and whose files the fix did not change, is not run again: the quick checks'
# run says it passed, "Carried over from ...", and the sign-off names it.

# part_passed_already: true when this run's word (context) already shows a pass on this head (sha) and base. The line sends a
# part, or the sign-off, a second time when GitHub holds the first run (#5197); whichever starts after the other passed runs
# nothing and says no "pending", which would hide that pass from the queue (#6709). A newer failure, another base or words that
# cannot be read are no pass, and the run goes on. Leaves the pass's own words in ppa_said, for this run to say again.
part_passed_already() {
  ppa_said=""
  [ -n "$base" ] || return 1
  ppa_words=$(gh api "repos/{owner}/{repo}/commits/$sha/statuses?per_page=100" --jq '.[] | [.context, .state, (.target_url // ""), (.description // "")] | @tsv' 2>/dev/null) || return 1
  ppa_said=$(printf '%s\n' "$ppa_words" | tr -d '\r' | awk -F'\t' -v c="$context" -v end="#on-$base" '
    $1 == c && ($2 == "success" || $2 == "failure") { ok = $2 == "success" && substr($3, length($3) - length(end) + 1) == end; said = $4; exit }
    END { if (ok) print said; exit !ok }')
}

# part_say_again: the pass found on the head, said again from this run's own
# address, so the line that sent this run hears it and waits no longer (#6940).
# Uses dispatched-run.sh's say and post.
part_say_again() {
  say "\"$context\" already passed on this commit and base, so nothing is run again."
  [ -z "$run_url" ] || post success "$ppa_said" || say "Could not post \"$context\" on $sha."
}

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

# The words of a part carried over start so; the line reads them as passed.
part_carried="Carried over from "

# part_carry SHA LIST RUNS: "PART<TAB>COMMIT<TAB>WHY" for each test part of
# LIST that need not run on SHA. Read by the trusted copy beside this script
# ($here: classes.txt and lib.sh), in the merge's checkout, with refs/line/base.
# A part is carried only when its newest word on the nearest earlier commit of
# the change that has one is a success that ran (or was itself carried), from
# a run of this repository (RUNS), proved against a commit the base holds; and
# the fix (what differs between that commit merged with that base and this
# merge) brings the part in by no class of its files or of the packages that
# use them (package_classes), holds no change to the
# checks themselves (class "ci") and no file of no class. Never carried: the
# quick checks, the app and the screens (no file lists), a part none of whose
# classes lists files, and anything in a full run. Whatever cannot be read
# carries nothing. Prints nothing when nothing is carried.
part_carry() {
  [ "${full:-yes}" = no ] && [ -f "$here/lib.sh" ] && [ -f "$here/classes.txt" ] && [ -f "$here/reach-lib.sh" ] || return 0
  (
    . "$here/lib.sh"; . "$here/reach-lib.sh"
    pc_rules=$(tr -d '\r' < "$here/classes.txt")
    # The test parts with files to tell a fix by.
    pc_left=""
    for pc_part in $2; do
      pc_cls=$(printf '%s\n' "$pc_rules" | awk -v n="$pc_part" '
        { sub(/#.*/, "") } $1 != "!parts" { next }
        { c = $2; rest = $0; sub(/^[ \t]*!parts[ \t]+[^ \t]+[ \t]*/, "", rest); m = split(rest, ps, ";")
          for (i = 1; i <= m; i++) { p = ps[i]; gsub(/^[ \t]+/, "", p); if (index(p, n "=") == 1) { gsub(/,/, " ", c); print c; exit } } }')
      for pc_c in $pc_cls; do
        if printf '%s\n' "$pc_rules" | awk -v c="$pc_c" '{ sub(/#.*/, "") } $1 == c && NF > 1 { f = 1 } END { exit !f }'; then pc_left="$pc_left $pc_part"; break; fi
      done
    done
    [ -n "$pc_left" ] || exit 0
    pc_older=$(git rev-list --first-parent --max-count=6 "$1" --not refs/line/base 2>/dev/null) || exit 0
    for pc_commit in $pc_older; do
      [ "$pc_commit" != "$1" ] || continue
      [ -n "$pc_left" ] || break
      pc_states=$(gh api "repos/{owner}/{repo}/commits/$pc_commit/status?per_page=100" --jq '.statuses[] | [.context, .state, (.target_url // ""), (.description // "")] | @tsv') || break
      pc_next=""
      for pc_part in $pc_left; do
        pc_line=$(printf '%s\n' "$pc_states" | tr -d '\r' | awk -F'\t' -v c="CI part: $pc_part" '$1 == c { print; exit }')
        [ -n "$pc_line" ] || { pc_next="$pc_next $pc_part"; continue; }
        [ "$(printf '%s\n' "$pc_line" | cut -f2)" = success ] || continue
        [ "$(printf '%s\n' "$pc_line" | cut -f4)" != "$part_not_needed" ] || continue
        pc_url=$(printf '%s\n' "$pc_line" | cut -f3)
        if [ -n "$3" ]; then case "$pc_url" in "$3"*) ;; *) continue ;; esac; fi
        case "$pc_url" in *"#on-"*) pc_base=${pc_url##*#on-} ;; *) continue ;; esac
        case "$pc_base" in ''|*[!0-9a-f]*) continue ;; esac
        git merge-base --is-ancestor "$pc_base" refs/line/base 2>/dev/null || continue
        pc_tree=$(git merge-tree --write-tree "$pc_base" "$pc_commit" 2>/dev/null) || continue
        pc_changed=$(git -c core.quotePath=false diff --name-only --no-renames "$pc_tree" HEAD 2>/dev/null) || continue
        pc_classes=$(classify_paths "$pc_changed" "$pc_rules")
        case " $pc_classes " in *" ci "*|*" other "*|*" all "*) continue ;; esac
        # A part is also brought in by a package that uses one the fix touched.
        pc_classes="$pc_classes $(package_classes "$pc_changed")"
        if class_parts "$pc_classes" "$pc_rules" | cut -f1 | grep -qxF "$pc_part"; then continue; fi
        printf '%s\t%s\t%s%s: it passed there, and the fix changed none of its files.\n' "$pc_part" "$pc_commit" "$part_carried" "$(printf '%s' "$pc_commit" | cut -c1-9)"
      done
      pc_left=$pc_next
    done
  )
  return 0
}

# part_announce SHA LIST [CARRIED]: each part of LIST but the quick checks with
# no word on SHA yet is said there as pending, naming no run, so a word a
# part's own run already gave is never written over; a part in CARRIED
# (part_carry's lines) is said as passed, carried over, by this run. 1 when
# the words on SHA could not be read or one could not be posted.
part_announce() {
  pa_have=$(gh api "repos/{owner}/{repo}/commits/$1/status?per_page=100" --jq '.statuses[] | .context') || return 1
  # A change paused by the time this run began is sent nothing more until resumed (queue/pause.sh, PW_PART_PAUSED).
  case ",${JOB_LABELS:-}," in
    *,queue:paused,*) pa_word="Waiting because this change is paused; resume it and what is unsent is sent" ;;
    *) pa_word="Waiting for a machine in line" ;;
  esac
  for pa_part in $2; do
    [ "$pa_part" != checks ] || continue
    if printf '%s\n' "$pa_have" | tr -d '\r' | grep -qxF "CI part: $pa_part"; then continue; fi
    pa_why=$(printf '%s\n' "${3:-}" | awk -F'\t' -v p="$pa_part" '$1 == p { print $3; exit }')
    if [ -n "$pa_why" ] && [ -n "${run_url:-}" ]; then
      gh api "repos/{owner}/{repo}/statuses/$1" -f state=success -f context="CI part: $pa_part" -f description="$pa_why" -f target_url="$run_url" >/dev/null || return 1
      continue
    fi
    gh api "repos/{owner}/{repo}/statuses/$1" -f state=pending -f context="CI part: $pa_part" -f description="$pa_word" >/dev/null || return 1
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
  sv_passed=""; sv_carried=""; sv_failed=""; sv_unfinished=""; sv_never=""; sv_other=""
  for sv_part in $1; do
    sv_line=$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v c="CI part: $sv_part" '$1 == c { print; exit }')
    sv_state=$(printf '%s\n' "$sv_line" | cut -f2)
    sv_url=$(printf '%s\n' "$sv_line" | cut -f3)
    if [ -n "$3" ]; then case "$sv_url" in "$3"*) ;; *) sv_state="" ;; esac; fi
    if [ "$sv_state" = success ] && [ "$(printf '%s\n' "$sv_line" | cut -f4)" = "$part_not_needed" ]; then sv_state=""; fi
    if [ "$sv_state" = success ] && [ -n "${4:-}" ]; then case "$sv_url" in *"#on-$4") ;; *) sv_state=other ;; esac; fi
    case "$sv_state" in
      success)
        case "$(printf '%s\n' "$sv_line" | cut -f4)" in "$part_carried"*) sv_carried="$sv_carried $sv_part" ;; *) sv_passed="$sv_passed $sv_part" ;; esac ;;
      failure) sv_failed="$sv_failed $sv_part" ;;
      error) sv_unfinished="$sv_unfinished $sv_part" ;;
      other) sv_other="$sv_other $sv_part" ;;
      *) sv_never="$sv_never $sv_part" ;;
    esac
  done
  if [ -z "$sv_failed$sv_unfinished$sv_never$sv_other" ]; then
    printf 'success\t%sPassed:%s.\n' "${sv_carried:+Carried over from before:$sv_carried. }" "$sv_passed"
    return 0
  fi
  sv_passed="$sv_passed$sv_carried"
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

# A batch's parts may run on the project's Linux machine while main's own check runs them on Windows, so a test that
# fails only on Windows passed its batch and turned main red hours later (#6187). The sign-off, already on a Windows
# machine for every change, runs the test blocks whose own file the change adds or edits (a suite's
# tests/blocks/*.sh, each run by its "section" name through that suite's tests/run.sh), and nothing else: never a
# second full set. Only where scripts/ci/linux-parts.txt names a part, only on Windows. 1, with the block named in
# other_why, when one fails. The blocks see no sign-in and none of the workflow's secrets.
other_system_blocks() {
  other_why=""
  case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ;; *) return 0 ;; esac
  grep -q '^[^#[:space:]]' "$here/linux-parts.txt" 2>/dev/null || return 0
  ob_files=$(git -c core.quotePath=false diff --name-only --no-renames --diff-filter=AM HEAD^1 HEAD -- '*tests/blocks/*.sh') || return 0
  [ -n "$ob_files" ] || return 0
  [ ! -f scripts/ci/gen-shipped-manifest.mjs ] || node scripts/ci/gen-shipped-manifest.mjs --current >/dev/null 2>&1 || :
  while IFS= read -r ob_file; do
    ob_top=${ob_file%tests/blocks/*}
    [ -f "${ob_top}tests/run.sh" ] || continue
    ob_name=$(sed -n "s/^section ['\"]\(.*\)['\"].*\$/\1/p" "$ob_file" | head -n 1 | tr -d '\r' | sed "s/'\"'\"'/'/g")
    [ -n "$ob_name" ] || continue
    say "Run on Windows, where main is checked: $ob_name"
    (cd "./$ob_top" && env -u GH_TOKEN -u GH_REPO -u GH_PACKAGES_TOKEN -u SECRETS_JSON -u VARS_JSON -u JOB_PR -u JOB_SHA \
      -u JOB_HEAD_REF -u JOB_BASE_REF -u JOB_LABELS -u JOB_PR_BODY -u JOB_CLASSES -u JOB_FULL -u JOB_PARTS \
      SIPNSHIP_TEST_PLACE=usual sh tests/run.sh --block "$ob_name" </dev/null >&2) || { other_why=$ob_name; return 1; }
  done <<EOF
$ob_files
EOF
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
    if [ "$pp_code" = 0 ] && ! other_system_blocks; then verdict failure "Fails on Windows, where main is checked: $other_why" 1; fi
    [ "$pp_state" = success ] || part_unrun "$sha" "$(part_waiting "$needed" "$pp_states")"
    verdict "$pp_state" "$(printf '%s\n' "$pp_word" | cut -f2-)" "$pp_code"
  fi
  case " $needed " in
    *" $one "*) ;;
    *) verdict success "$part_not_needed" 0 ;;
  esac
  [ "$one" = checks ] || return 0
  pp_carried=$(part_carry "$sha" "$needed" "${run_url:+${run_url%/actions/runs/*}/actions/runs/}")
  [ -z "$pp_carried" ] || say "Carried over from an earlier commit, not run again: $(printf '%s\n' "$pp_carried" | cut -f1 | tr '\n' ' ')"
  part_announce "$sha" "$needed" "$pp_carried" || verdict error "Could not say on the commit which parts this change needs; run it again." 1
  inall=$(part_in_all "$needed")
  post pending "Running the quick checks$inall" || verdict error "Could not say on the commit which parts this change needs; run it again." 1
  return 0
}
