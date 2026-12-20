#!/bin/sh
# required_parts_say: split out of gate-lib.sh (which was over its line
# limit) so each file stays small. Needs lib.sh's class_parts, already
# sourced by every caller of this file. Functions only.

# required_parts_say CLASSES RULES CHECKS
# For a pull request whose own run must prove its test parts (own_run_decide
# or full_run_decide said "yes"), the parts CLASSES calls for (the "!parts"
# lines of RULES, as class_parts reads them) that did not pass on this
# commit: one plain line each, naming the part and the classes whose
# "!parts" line called for it, so a refusal names the rule that decided it
# was needed (#2318, "says which rule decided a part was not needed").
# CHECKS is "name<TAB>outcome" per check run on the commit (queue/state.sh's
# check_lines): a matrix part's own check is named "tests (NAME)" by GitHub,
# whatever the job's own name. Nothing when every part called for passed;
# "green" from the one summary check is not enough when one of these is
# skipped or still red, since a later run of the same commit (after the pull
# request's title, body or labels changed) can report success having asked
# for fewer parts than the files still call for.
required_parts_say() {
  rp_rules=$2
  printf '%s\n' "$(class_parts "$1" "$rp_rules")" | while IFS="$(printf '\t')" read -r rp_name rp_cmd; do
    [ -n "$rp_name" ] || continue
    rp_why=$(printf '%s\n' "$rp_rules" | tr -d '\r' | awk -v n="$rp_name" '
      { sub(/#.*/, "") } $1 != "!parts" { next }
      { rest = $0; sub(/^[ \t]*!parts[ \t]+[^ \t]+[ \t]*/, "", rest); m = split(rest, ps, ";")
        for (i = 1; i <= m; i++) { p = ps[i]; gsub(/^[ \t]+/, "", p); if (index(p, n "=") == 1) { c = $2; gsub(/,/, ", ", c); print c; exit } } }')
    rp_state=$(printf '%s\n' "$3" | tr -d '\r' | awk -F'\t' -v n="tests ($rp_name)" '$1 == n { print tolower($2); f = 1 } END { if (!f) print "missing" }')
    case "$rp_state" in
      success) ;;
      missing) echo "$rp_name: its class ($rp_why) calls for this test part, on its \"!parts\" line of classes.txt, but \"tests ($rp_name)\" has not run on this commit" ;;
      *) echo "$rp_name: its class ($rp_why) calls for this test part, on its \"!parts\" line of classes.txt, but \"tests ($rp_name)\" is $rp_state on this commit, not passed" ;;
    esac
  done
}

# proof_missing CLASSES RULES CHECKS: under "!prove-once" (gate-lib.sh's
# prove_once_on, #3863), what a change's head lacks before it may land on its
# own checks: required_parts_say's lines for its test parts, and a line for
# "app" or "screens" when its classes call for that job (the classes ci.yml's
# own "if" lines name, matched as whole words, so it never asks for a job
# ci.yml would not run). Nothing when everything its files need passed on this
# commit. Ends 0 on any input, an empty or unreadable CHECKS included.
proof_missing() {
  required_parts_say "$1" "$2" "$3" || true
  for pm_job in app screens; do
    pm_want="app core deps tests other"; [ "$pm_job" = app ] || pm_want="app other"
    pm_hit=no; for pm_c in $1; do case " $pm_want " in *" $pm_c "*) pm_hit=yes ;; esac; done
    [ "$pm_hit" = yes ] || continue
    pm_state=$(printf '%s\n' "$3" | tr -d '\r' | awk -F'\t' -v n="$pm_job" '$1 == n { s = tolower($2) } END { print (s == "" ? "missing" : s) }')
    case "$pm_state" in
      success) ;;
      missing) echo "$pm_job: its classes call for the \"$pm_job\" job, which has not run on this commit" ;;
      *) echo "$pm_job: its classes call for the \"$pm_job\" job, which is $pm_state on this commit, not passed" ;;
    esac
  done
  return 0
}

# proof_refusal_say MISSING: the line a change is told when it would land on
# its own checks with its tests not run there (#3863): the checks that did not
# pass, by the names its page shows ("CI part: NAME" for a head the line checked, whose lines say so), and what happens next.
# Never fails.
proof_refusal_say() {
  prs_names=$(printf '%s\n' "$1" | tr -d '\r' | awk -F': ' 'NF > 1 { n = (index($0, "\"CI part: ") ? "CI part: " $1 : (($1 == "app" || $1 == "screens") ? $1 : "tests (" $1 ")")); o = o (o == "" ? "" : ", ") n } END { print o }')
  printf 'its tests have not run on this exact version yet, and a change lands only where they passed; it goes into a batch, whose one full run tests it (checks not yet passed: %s)\n' "${prs_names:-none named}"
}

# parts_run_decide FULL CLASSES RULES: "yes" when a run of a change of CLASSES
# holds its test parts (the "tests" job's matrix is not []): a full run
# (FULL "yes"), or a class on the "!own-run" line of RULES. The one rule the
# classify job decides the matrix by, and a check that leaves its work to a
# test part of the same run asks; needs gate-lib.sh's own_run_decide.
parts_run_decide() {
  # A head that only makes the generated lists over a green one (lists_carry) holds no parts (#4540).
  if [ "${4:-}" = carry ]; then echo no; return 0; fi
  if [ "$1" = yes ] || [ "$(own_run_decide "$2" "$3")" = yes ]; then echo yes; else echo no; fi
}

# touched_own_decide FULL RULES CARRY: "yes" when a change that is not a full run, and not the queue's list commit
# (CARRY "carry"), runs the tests of what it touched on its own pull request: the "!touched-own-run" line of RULES is
# on (#4989). A change offered to a batch has then passed its own blocks and packages, so a failing test is found in
# under two minutes on the change, not by the batch's full run, which fails for every member and is run again in
# halves. The full run stays the batch's. Pure.
touched_own_decide() {
  if [ "$1" = yes ] || [ "${3:-}" = carry ]; then echo no; return 0; fi
  if printf '%s\n' "$2" | tr -d '\r' | grep -q '^[[:space:]]*!touched-own-run[[:space:]]*$'; then echo yes; else echo no; fi
}

# lists_carry_decide PARENTS FILES PARENT_STATE BEHIND: "yes" when a pull request's head commit is only the queue's list commit over
# a head whose required check passed (#4540): exactly one parent, the files it changed all among the two generated lists
# (plugin/shipped-manifest.json, plugin/templates/KNOWN.txt) and at least one, the parent's required check "success", and
# the head not behind its base (BEHIND 0). Anything else, an unread value included, is "no": the run is in full, as always. Pure.
lists_carry_decide() {
  [ "$1" = 1 ] && [ "$3" = success ] && [ "$4" = 0 ] || { echo no; return 0; }
  lcd_all=$(printf '%s\n' "$2" | tr ' ' '\n' | tr -d '\r' | sed '/^$/d')
  lcd_other=$(printf '%s\n' "$lcd_all" | grep -vxF "$(printf '%s\n' plugin/templates/KNOWN.txt plugin/shipped-manifest.json)") || true
  if [ -n "$lcd_all" ] && [ -z "$lcd_other" ]; then echo yes; else echo no; fi
}

# lists_carry HEAD BASEREF [CLASSES RULES MODE]: lists_carry_decide for the commit HEAD, read from GitHub (the commit, its parent's check runs, how far
# behind BASEREF it is): "yes PARENT" when the test parts its parent already passed need not run again over a commit that
# only makes the generated lists, "no" otherwise; a read that fails is "no". The commit's own quick checks still run and
# check those lists. Needs gh and the repository. Ends 0.
# With the runner line on, a parent's "CI passed" is green by handing over to the line (scripts/ci/signoff-line.sh), which
# proves "checks" alone, never the test parts (#4615). Such a parent carries only when the caller names the classes and rules
# it needs proven and MODE ("jobs" asks "app" and "screens" too, "parts" the test parts alone), and the line's own words on
# exactly that parent show every one passed (line_parts_proof). A caller that names none (the classify job, the package
# type-check) gets "no" for such a parent, and so does a parent whose hand-over cannot be read (line-read.sh is not at hand):
# everything runs, as for any read that fails. With the line off, the answer is as it always was.
lists_carry() {
  [ -n "${1:-}" ] && [ -n "${2:-}" ] || { echo no; return 0; }
  lc_row=$(gh api "repos/{owner}/{repo}/commits/$1" --jq '[(.parents | length), (.parents[0].sha // ""), ([.files[].filename] | join(" "))] | @tsv' 2>/dev/null) || { echo no; return 0; }
  lc_n=$(printf '%s' "$lc_row" | cut -f1 | tr -d '\r'); lc_p=$(printf '%s' "$lc_row" | cut -f2 | tr -d '\r'); lc_f=$(printf '%s' "$lc_row" | cut -f3-)
  [ "$lc_n" = 1 ] && [ -n "$lc_p" ] || { echo no; return 0; }
  lc_runs=$(gh api "repos/{owner}/{repo}/commits/$lc_p/check-runs?per_page=100" --jq '.check_runs[] | [.name, .status, (.conclusion // "")] | @tsv' 2>/dev/null) || lc_runs=""
  lc_s=$(printf '%s\n' "$lc_runs" | tr -d '\r' | awk -F'\t' -v w="${QUEUE_SUMMARY_CHECK:-CI passed}" '$1 == w { print $3; exit }')
  lc_b=$(gh api "repos/{owner}/{repo}/compare/$2...$1" --jq .behind_by 2>/dev/null) || lc_b=""
  [ "$(lists_carry_decide "$lc_n" "$lc_f" "$(printf '%s' "$lc_s" | tr -d '\r')" "$(printf '%s' "$lc_b" | tr -d '\r')")" = yes ] || { echo no; return 0; }
  # The parent's green may be the line's hand-over: then only its own words on that commit say what passed.
  if ! command -v line_left_lines >/dev/null 2>&1; then
    for lc_f2 in "${here:-.}/queue/line-read.sh" scripts/ci/queue/line-read.sh; do [ ! -f "$lc_f2" ] || { . "$lc_f2"; break; }; done
  fi
  command -v line_left_lines >/dev/null 2>&1 && command -v line_parts_proof >/dev/null 2>&1 || { echo no; return 0; }
  if [ "$(line_left_lines "$lc_runs")" = yes ]; then
    [ -n "${5:-}" ] || { echo no; return 0; }
    lc_jobs=""; [ "$5" != jobs ] || lc_jobs=jobs
    lc_rc=0; lc_miss=$(line_parts_proof "${3:-}" "${4:-}" "$lc_p" $lc_jobs 2>/dev/null) || lc_rc=$?
    [ "$lc_rc" -eq 0 ] && [ -z "$lc_miss" ] || { echo no; return 0; }
  fi
  echo "yes $lc_p"
  return 0
}

# lists_carry_say PARENT: why the test parts are not asked of such a head, in plain words, for the audit that names a missing part.
lists_carry_say() { printf 'its test parts were left out on purpose: this head only makes the generated template lists over %s, whose checks passed, and its own quick checks still check the lists\n' "$(printf '%s' "$1" | cut -c1-12)"; }
