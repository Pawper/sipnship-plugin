section 'a change with no closes line, a closed issue, an idle issue and a refused fix push are all read as they are (drive)'
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
. "$root/scripts/drive/held-running-lib.sh"
. "$root/scripts/drive/stale-lib.sh"
. "$root/scripts/drive/held-round-lib.sh"
. "$root/scripts/drive/round-state-lib.sh"
. "$root/scripts/drive/round-lib.sh"
. "$root/scripts/drive/closes-lib.sh"
. "$root/scripts/drive/closed-lib.sh"
. "$root/scripts/drive/idle-lib.sh"
. "$root/scripts/drive/fix-side-lib.sh"; . "$root/scripts/drive/left-lib.sh"
cl_t=$(printf '\t'); cl_us=$(printf '\037')
# Maya's rooftop-garden app: a spec draft opened before the closes rule says "Part of" and no "Closes".
eq "a change that says Part of and no Closes is one the check would fail" "201" "$(closes_missing "$(printf '201\tspec-bed-map\t\n202\tissue-5\t5\n203\tbatch-2026-11-21\t\n')")"
eq "a body with a Closes line has one" "yes" "$(closes_has_line "$(printf 'Spec: specs/bed-map\nCloses #5\n')")"
eq "a body that says Part of has none" "no" "$(closes_has_line "$(printf 'Part of #5\n')")"
eq "a body that says what is left of its Part of passes with no Closes line" "yes" "$(closes_has_line "$(printf 'Part of #5: the dry bed warning\n')")"
eq "and the plan says nothing of such a change" "" "$(closes_notes "$(printf 'pr\t203\tBed map\n')" "203${cl_us}issue-5${cl_us}a1${cl_us}${cl_us}${cl_us}" 203)"
. "$root/templates/scripts/ci/queue/rules-batch.sh"
eq "a batch carries a first piece's line whole, so it passes the check as its member did" "Part of #5: the dry bed warning" "$(carried_refs "$(printf 'Part of #5: the dry bed warning\nPart of #7\n')" 201)"
. "$root/scripts/drive/claim-lib.sh"
eq "a claim reads a first piece as carrying its issue" "1 1" "$(printf '%s' "$CLAIM_CARRIES_JQ" | grep -c 'part of') $(grep -c 'rel_pr=.*CLAIM_CARRIES_JQ' "$root/scripts/drive/claim.sh")"
eq "the issue a change says it is part of is read" "5" "$(closes_part_of "$(printf 'Spec: specs/bed-map\nPart of #5\n')")"
eq "every Part of line is read, in the body's own order" "5
7" "$(closes_part_of_all "$(printf 'Spec: specs/bed-map\nPart of #5\nPart of #7\n')")"
eq "of several builds, the one still open is picked, not the first" "7" "$(closes_pick_open_build "$(printf '5\n7\n')" "$(printf '5\tclosed\n7\topen\n')")"
eq "with none open, the first is picked anyway" "5" "$(closes_pick_open_build "$(printf '5\n7\n')" "$(printf '5\tclosed\n7\tclosed\n')")"
eq "with one candidate and no state read, the candidate itself is picked" "5" "$(closes_pick_open_build "$(printf '5\n')" "")"
eq "with no candidate at all, nothing is picked" "" "$(closes_pick_open_build "" "")"
eq "a change of only specs and mocks is the spec and mocks of a build" "yes" "$(closes_spec_only "$(printf 'specs/bed-map/spec.md\ndesign/mocks/bed-map.html\n')")"
eq "a change that also touches code is not" "no" "$(closes_spec_only "$(printf 'specs/bed-map/spec.md\nsrc/beds.ts\n')")"
eq "the small issue is named for the spec and mocks" "The spec and mocks of Show the bed map" "$(closes_spec_title 'Show the bed map')"
cl_body=$(closes_add_line "$(printf 'Spec: specs/bed-map\nPart of #5\n')" 90 5 'Show the bed map')
eq "the added body closes the small issue" "1" "$(printf '%s\n' "$cl_body" | grep -c '^Closes #90$')"
eq "and the pass's new body now passes the closes check's own rule" "yes" "$(closes_has_line "$cl_body")"
eq "the build's issue stays open and is named in plain words" "1" "$(printf '%s\n' "$cl_body" | grep -c 'The build itself, "Show the bed map" (#5), stays open')"
cl_check=$(PR_BODY='Part of #5' sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "the check says why, in words the builder can use" "1 1" "$(printf '%s\n' "$cl_check" | grep -c 'closes no issue') $(printf '%s\n' "$cl_check" | grep -c 'Closes #N')"
eq "the Work tab line says the agent is on it and nothing is needed" "“Show the bed map” is approved, but a check stopped it: it names no issue it closes. Your agent is on it, and nothing is needed from you." "$(closes_builder_words 'Show the bed map')"
# A change may close an issue only when it builds what the issue's "What done looks like" asks; a
# leftover naming the closed issue's own title again, or a leftover that is itself already a
# leftover of something else, builds none of it and compounds the chain instead (#2399).
# The stand-in commands are files, not exported functions: a plain sh (dash) has no export -f, and the script reads them as commands.
cs_bin=$(mktemp -d)
cat > "$cs_bin/cs_state" <<'CSEOF'
#!/bin/sh
case "$1" in 90) echo open ;; 91) echo open ;; 95) echo open ;; 214) echo open ;; *) echo closed ;; esac
CSEOF
chmod +x "$cs_bin/cs_state"
cat > "$cs_bin/cs_title" <<'CSEOF'
#!/bin/sh
case "$1" in 5) echo 'Show the bed map' ;; 90) echo 'Show the bed map' ;; 91) echo 'Tint the beds' ;; *) echo '' ;; esac
CSEOF
chmod +x "$cs_bin/cs_title"
cat > "$cs_bin/cs_body" <<'CSEOF'
#!/bin/sh
case "$1" in 90) printf 'Leftover of #5.\n' ;; 91) printf 'Leftover of #5.\n' ;; 95) printf 'Leftover: #91\nStill asking the same thing.\n' ;; 214) printf '## What done looks like\n\n- The bed map shows every bed fill level\n- A bed with no sensor says so\n' ;; *) printf '' ;; esac
CSEOF
chmod +x "$cs_bin/cs_body"
ISSUE_STATE_CMD="$cs_bin/cs_state" ISSUE_TITLE_CMD="$cs_bin/cs_title" ISSUE_BODY_CMD="$cs_bin/cs_body"
export ISSUE_STATE_CMD ISSUE_TITLE_CMD ISSUE_BODY_CMD
cs_dup=$(PR_BODY=$(printf 'Closes #5\nLeftover: #90\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a leftover whose title repeats the closed issue's own title fails, naming both" "1" "$(printf '%s\n' "$cs_dup" | grep -c 'Leftover: #90 repeats the exact title of #5')"
cs_chain=$(PR_BODY=$(printf 'Closes #5\nLeftover: #95\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a leftover of a leftover fails, naming what it already traces back to" "1" "$(printf '%s\n' "$cs_chain" | grep -c 'Leftover: #95 is itself a leftover (its own body names Leftover: #91)')"
cs_ok=$(PR_BODY=$(printf 'Closes #5\nLeftover: #91\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a leftover with a different title and no leftover of its own passes" "Closes check passed." "$cs_ok"
# A change that builds part of an issue without closing it names which line, word for word: "Built
# #N: <the line>" (#2453, D7). Empty text, or text matching none of #N's own lines, fails.
cs_built_ok=$(PR_BODY=$(printf 'Closes #5\nRefs #214\nBuilt #214: The bed map shows every bed fill level\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a Built line quoting one of the issue's own lines, beside a Closes of something else, passes" "Closes check passed." "$cs_built_ok"
cs_built_empty=$(PR_BODY=$(printf 'Closes #5\nRefs #214\nBuilt #214:\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a Built line naming no text fails, saying to quote the line word for word" "1" "$(printf '%s\n' "$cs_built_empty" | grep -c 'Built #214: names no line')"
cs_built_bad=$(PR_BODY=$(printf 'Closes #5\nRefs #214\nBuilt #214: Not a real line\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a Built line matching none of #214's own lines fails, naming it" "1" "$(printf '%s\n' "$cs_built_bad" | grep -c 'Built #214: "Not a real line" matches none')"
# A leftover that was open when the change opened and was closed as completed after is built, not
# missing (#3018); one closed before, closed as not planned, or that is a pull request still fails.
cat > "$cs_bin/cs_closed" <<'CSEOF'
#!/bin/sh
case "$1" in 7) echo '2026-11-26T20:00:00Z completed issue' ;; 8) echo '2026-11-24T20:00:00Z completed issue' ;; 9) echo '2026-11-26T20:00:00Z not_planned issue' ;; 10) echo '2026-11-26T20:00:00Z completed pr' ;; *) echo '' ;; esac
CSEOF
chmod +x "$cs_bin/cs_closed"
ISSUE_CLOSED_CMD="$cs_bin/cs_closed" PR_OPENED_AT=2026-11-26T10:00:00Z; export ISSUE_CLOSED_CMD PR_OPENED_AT
cs_since=$(PR_BODY=$(printf 'Closes #5\nLeftover: #7\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a leftover closed as completed after the change opened passes and says it has been built" "Leftover: #7 has been built since this change opened, so what it left undone is done.
Closes check passed." "$cs_since"
cs_before=$(PR_BODY=$(printf 'Closes #5\nLeftover: #8\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a leftover closed before the change opened still fails" "1" "$(printf '%s\n' "$cs_before" | grep -c 'Leftover: #8 is not an open issue (closed)')"
cs_np=$(PR_BODY=$(printf 'Closes #5\nLeftover: #9\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a leftover closed as not planned still fails" "1" "$(printf '%s\n' "$cs_np" | grep -c 'Leftover: #9 is not an open issue (closed)')"
cs_pr=$(PR_BODY=$(printf 'Closes #5\nLeftover: #10\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a leftover that is a pull request still fails" "1" "$(printf '%s\n' "$cs_pr" | grep -c 'Leftover: #10 is not an open issue (closed)')"
cs_gone=$(PR_BODY=$(printf 'Closes #5\nLeftover: #11\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "a leftover whose close cannot be read fails as before" "1" "$(printf '%s\n' "$cs_gone" | grep -c 'Leftover: #11 is not an open issue (closed)')"
PR_OPENED_AT=; cs_noopen=$(PR_BODY=$(printf 'Closes #5\nLeftover: #7\n') sh "$root/templates/scripts/ci/closes-check.sh" 2>&1)
eq "with no opening time to read, a closed leftover fails as before" "1" "$(printf '%s\n' "$cs_noopen" | grep -c 'Leftover: #7 is not an open issue (closed)')"
unset ISSUE_CLOSED_CMD PR_OPENED_AT
unset ISSUE_STATE_CMD ISSUE_TITLE_CMD ISSUE_BODY_CMD
cl_prs="201${cl_us}spec-bed-map${cl_us}${cl_us}y${cl_us}${cl_us}"
eq "the plan says a change the check would fail, before the owner meets it" "closes: pull request #201 “Show the bed map” would fail the closes check: it names no issue it closes. The closes pass gives it one, or asks you which issue it closes." "$(closes_notes "$(printf 'pr\t201\tShow the bed map\tSUCCESS\tMERGEABLE\tspec-bed-map\t\t\n')" "$cl_prs")"
cl_unread=$( gh() { printf '201\n'; return 124; }; closes_part_prs "$cl_prs" )
eq "a read of the Part of lines that did not finish is unread, never an empty or half answer" "unread" "$cl_unread"
cl_n=$(closes_notes "$(printf 'pr\t201\tShow the bed map\n')" "$cl_prs" "$cl_unread")
eq "the plan then calls no change missing an issue, it says it could not check" "0 1" "$(printf '%s\n' "$cl_n" | grep -c 'would fail the closes check') $(printf '%s\n' "$cl_n" | grep -c '^closes: could not check')"
eq "a read that finds no Part of line is still an empty answer" "" "$( gh() { :; }; closes_part_prs "$cl_prs" )"
eq "none is said when every change closes one" "" "$(closes_notes "$(printf 'pr\t202\tWater\n')" "202${cl_us}issue-5${cl_us}${cl_us}x${cl_us}${cl_us}5")"
# A hold reads only Closes: a held change that says Part of holds nothing.
eq "a held change that only says Part of holds no issue" "" "$(held_only_issues "$(printf '201\tyes\t\t31\n')")"
eq "a held change that closes one holds it" "31" "$(held_only_issues "$(printf '201\tyes\t31\n')")"
cl_facts=$(printf 'issue\t31\tShow the bed map\tstate:ready\t2026-11-21T09:00:00Z\t\n')
eq "a ready issue a held change only refers to is not held back by it" "" "$(carried_holds "$cl_facts" "$(printf '201\tyes\t\t31\n')")"
eq "one a held change closes still is" "hold${cl_t}31${cl_t}Show the bed map${cl_t}Its pull request (#201) is held for your read; no agent is started on it" "$(carried_holds "$cl_facts" "$(printf '201\tyes\t31\n')")"
eq "pull_link_row carries no refs field" "201${cl_t}yes${cl_t}" "$(pull_link_row "201${cl_us}issue-5${cl_us}${cl_us}${cl_us}Queue: hold${cl_us}${cl_us}31")"
# A closed issue is never a running unit and never something another waits on.
cl_state() { case "$1" in 31) echo closed ;; *) echo open ;; esac; }
ISSUE_STATE_CMD=cl_state; export ISSUE_STATE_CMD
cl_board=$(printf 'issue\t31\tShow the bed map\tstate:in-progress\t2026-11-21T09:00:00Z\t\nissue\t32\tWater the roof beds\tstate:in-progress\t2026-11-21T09:00:00Z\t\nissue\t41\tAdd a rain sensor\tstate:ready\t2026-11-21T07:00:00Z\t\n')
cl_left=$(PLAN_PUBLISH=no facts_without_closed "$cl_board" | cut -f2 | tr '\n' ' ')
eq "a closed In progress issue is left out of the board, an open one and a ready one stay" "32 41 " "$cl_left"
eq "closed_among names the closed ones" "31" "$(closed_among "$(printf '31\n32\n')")"
# #3876: the In progress issues are asked about in one read; one that read leaves out, or a read that fails, is asked alone.
cl_one=$( unset ISSUE_STATE_CMD; cl_calls=0
  gh() { case "$2" in graphql) cl_calls=$((cl_calls + 1)); printf '31\tclosed\n' ;; *) cl_calls=$((cl_calls + 10)); echo open ;; esac; }
  cl_l=$(PLAN_PUBLISH=no facts_without_closed "$cl_board" | cut -f2 | tr '\n' ' '); printf '%s|' "$cl_l"
  gh() { case "$2" in graphql) return 1 ;; *) case "$2" in *issues/31) echo closed ;; *) echo open ;; esac ;; esac; }
  PLAN_PUBLISH=no facts_without_closed "$cl_board" | cut -f2 | tr '\n' ' ' )
eq "one read names the closed one; with the read failing each is asked alone, to the same board" "32 41 |32 41 " "$cl_one"
eq "labels that could not be read are never written over with none" "closed: could not read #31's labels, so its State label is left for the next look.|0" "$(cl_put=$(mktemp); gh() { case "$*" in *"-X PUT"*) echo put >> "$cl_put" ;; *) return 1 ;; esac; }; closed_unlabel 31 | tr -d '\n'; printf '|%s' "$(wc -l < "$cl_put" | tr -d ' ')")"
eq "the one read asks GitHub for every number at once and reads a merged change as closed" "1 1" "$(grep -c 'issueOrPullRequest(number: \$isr_n)' "$root/scripts/drive/closed-lib.sh") $(grep -c 'if . == "merged" then "closed"' "$root/scripts/drive/closed-lib.sh")"
cl_round=$(printf '%s\n' '2026-11-21T08:00:00Z	me	<!-- sipnship-proposal {"status":"proposed","held":[{"issues":[41],"why":"Waits on a change that has not landed","waitsOn":[31]}]} -->')
eq "an issue waiting on one still open keeps its hold" "1" "$(published_holds "$cl_round" "$cl_board" | grep -c '^hold	41	')"
eq "the same hold, once what it waits on has closed, is dropped as the board is read" "0" "$(published_holds "$cl_round" "$(PLAN_PUBLISH=no facts_without_closed "$cl_board")" | grep -c '^hold	41	')"
cl_started=$(printf '%s\n' '2026-11-21T08:00:00Z	me	<!-- sipnship-proposal {"status":"started","units":[{"issues":[31],"pr":0}]} -->')
eq "a round whose issues closed a minute ago is running nothing" "" "$(running_round "$cl_started" "$(without_issues "31" "$(closed_among 31)")")"
eq "a closed issue with a stale label is not counted as in progress" "32" "$(without_issues "$(printf '31\n32\n')" "$(closed_among "$(printf '31\n32\n')")")"
# #6049: all the numbers in one read, one call each only for what that read leaves out.
cl_ca=$( unset ISSUE_STATE_CMD
  gh() { case "$2" in graphql) printf '31\tclosed\n32\topen\n' ;; *) case "$2" in *issues/33) echo closed ;; *) echo alone-"$2" ;; esac ;; esac; }
  closed_among "$(printf '31\n32\n33\n')" | tr '\n' ' ' )
eq "closed_among reads them together and asks alone only for one the read left out" "31 33 " "$cl_ca"
eq "a closed issue's labels lose every State label and keep the rest" '{"labels":["design","drive"]}' "$(closed_labels_json "$(printf 'state:in-progress\ndesign\nstate: ready\ndrive\n')")"
unset ISSUE_STATE_CMD
# Closing an issue takes its State label off in the same step that closes it: the board library makes the one
# label write, so the state script and the nightly board sync both clear it rather than setting a new State.
cl_bl="$root/templates/scripts/board-lib.sh"
eq "an open issue gets the label for its state" "state:in-progress" "$(sh -c '. "$0"; state_label_to_set "In progress" false' "$cl_bl")"
eq "a closed one gets none, however the state was said" "" "$(sh -c '. "$0"; state_label_to_set Ready true; state_label_to_set Ready closed; state_label_to_set Ready CLOSED' "$cl_bl")"
eq "one nothing is known about keeps its label" "state:ready" "$(sh -c '. "$0"; state_label_to_set Ready ""' "$cl_bl")"
cl_dir=$(mktemp -d)
mkdir -p "$cl_dir/bin"
cat > "$cl_dir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"-X PUT"*labels*) cat > "$CL_PUT" ;;
  *"issues/31/labels"*) printf 'bug\nstate:in-progress\n' ;;
  *"issues/31"*) echo https://github.com/maya/rooftop-garden/issues/31 ;;
  *"project view"*) echo PVT_1 ;;
  *'name == "State"'*) echo FIELD_STATE ;;
  *'name == "Status"'*) echo FIELD_STATUS ;;
  *'id == "FIELD_STATE"'*) echo OPT_STATE ;;
  *'id == "FIELD_STATUS"'*) echo OPT_STATUS ;;
  *item-list*) echo ITEM_1 ;;
esac
exit 0
GH
chmod +x "$cl_dir/bin/gh"
cl_apply() { CL_PUT="$cl_dir/put.json" PATH="$cl_dir/bin:$PATH" sh -c '. "$0"; board_load 1 maya >/dev/null; board_apply 31 "In progress" "$1"' "$cl_bl" "$1"; }
eq "an open issue's label write adds its state label and keeps the rest" "issue 31: state:in-progress set, State = In progress, Status = In Progress {\"labels\":[\"bug\",\"state:in-progress\"]}" "$(cl_apply false) $(cat "$cl_dir/put.json")"
eq "a closed one's takes every state label off instead, and the board still records it Done" "issue 31: its State label taken off (it is closed), State = In progress, Status = Done {\"labels\":[\"bug\"]}" "$(cl_apply true) $(cat "$cl_dir/put.json")"
eq "the state script and the board sync both go through it" "1 1" "$(grep -c 'state_label_to_set "\$state" "\$closed"' "$root/templates/scripts/state.sh") $(grep -c 'state_label_to_set "\$want" "\$closed"' "$root/templates/scripts/board-sync.sh")"
# The nightly audit names a closed issue a close left a State on, and an open change the closes check would fail.
cl_adir=$(mktemp -d)
mkdir -p "$cl_adir/bin"
cat > "$cl_adir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"labels=state:in-progress"*) echo 41 ;;
  *"labels=state: ready"*) echo 42 ;;
  *"pulls?state=open"*) printf '201\tShow the bed map\tspec-bed-map\tSpec: specs/bed-map\037Part of #5\n202\tWater the roof beds\tissue-5\tCloses #5\n203\tLand two changes together\tbatch-2026-11-21\t\n204\tStart the rain log\tissue-6\tPart of #6: show the log on the map\n' ;;
esac
exit 0
GH
chmod +x "$cl_adir/bin/gh"
cl_audit() { PATH="$cl_adir/bin:$PATH" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/$1"; }
eq "a closed issue left In progress or Ready is named, in whichever form the project names its labels" "#41 still carries state:in-progress though it is closed.
#42 still carries state: ready though it is closed." "$(cl_audit closed-state-audit.sh)"
eq "a change naming no issue it closes is named, and neither the one that does nor the queue's own batch" "#201 “Show the bed map” names no issue it closes, so the closes check would fail it." "$(cl_audit closes-check-audit.sh)"
eq "with no repository named neither says anything" "" "$(GH_REPO= sh "$root/templates/scripts/ci/closed-state-audit.sh")$(GH_REPO= sh "$root/templates/scripts/ci/closes-check-audit.sh")"
eq "the audit workflow runs both and adds their lines" "1 1 1 1" "$(grep -c 'closedstate=\$(sh scripts/ci/closed-state-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh") $(grep -c 'if \[ -n "\$closedstate" \]' "$root/templates/scripts/ci/nightly-audit.sh") $(grep -c 'closescheck=\$(sh scripts/ci/closes-check-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh") $(grep -c 'if \[ -n "\$closescheck" \]' "$root/templates/scripts/ci/nightly-audit.sh")"
eq "the plugin owns both scripts" "2" "$(grep -cE '^scripts/ci/close(d-state|s-check)-audit\.sh$' "$root/templates/OWNED.txt")"
# The nightly audit names an open issue whose every "What done looks like" line is built (#2616).
cl_bdir=$(mktemp -d)
mkdir -p "$cl_bdir/bin"
cat > "$cl_bdir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"issues/comments"*) printf 'Built #61: Show the rain on each bed\n' ;;
  *"pulls?state=closed"*) printf 'Built #61: Water the beds   on a timer\nBuilt #62: Show the sun on each bed\n' ;;
  *"issues?state=open"*)
    printf '61\tPlan the rooftop beds\t## What done looks like\037\037- Show the rain on each bed\037- Water the beds on a timer\037\037## Notes\037- Not a line\n'
    printf '62\tShow the sun hours\t## What done looks like\037- Show the sun on each bed\037- Warn when a bed is shaded\n'
    printf '63\tOrder the soil\tNo section here\n'
    ;;
esac
exit 0
GH
chmod +x "$cl_bdir/bin/gh"
eq "an issue with every line built, by a comment and by a landed change, is named; one with a line left or no lines is not" '#61 "Plan the rooftop beds" has every line of its "What done looks like" built and is still open.' "$(PATH="$cl_bdir/bin:$PATH" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/built-audit.sh")"
eq "with no repository named it says nothing" "" "$(GH_REPO= sh "$root/templates/scripts/ci/built-audit.sh")"
eq "the audit workflow runs it and adds its lines, and the plugin owns it" "1 1 1" "$(grep -c 'builtall=\$(sh scripts/ci/built-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh") $(grep -c 'if \[ -n "\$builtall" \]' "$root/templates/scripts/ci/nightly-audit.sh") $(grep -cx 'scripts/ci/built-audit.sh' "$root/templates/OWNED.txt")"
# An In progress issue nobody is on is free to pick up again.
cl_now=$(date -u -d 2026-11-21T10:00:00Z +%s)
cl_idle=$(printf 'issue\t51\tAdd a rain sensor\tstate:in-progress\t2026-11-21T00:00:00Z\t\n')
eq "an In progress issue with no agent, pull request or commit is idle" "51" "$(idle_in_progress "$cl_idle" "" "" "$cl_now" "")"
eq "one with an open pull request is not" "" "$(idle_in_progress "$cl_idle" "$(printf '301\tno\t51\n')" "" "$cl_now" "")"
eq "one with a commit on its branch is not" "" "$(idle_in_progress "$cl_idle" "" "$(printf '1780000000\torigin/issue-51\n')" "$cl_now" "")"
eq "one an agent was sent to this round is not" "" "$(idle_in_progress "$cl_idle" "" "" "$cl_now" "$(printf '\t51\n')")"
# A unit is running only while it has evidence: with no STARTED given (an older caller) a unit's own issue is
# left alone forever, as above; given the round's own start, the grace covers only a unit just started, past
# which no branch and no pull request means nobody is on it after all (#2451).
eq "a unit member started long ago with still no evidence is idle now, not exempt forever" "51" "$(idle_in_progress "$cl_idle" "" "" "$cl_now" "$(printf '\t51\n')" "" "$((cl_now - 1000))")"
eq "the same unit, started moments ago, still keeps its grace" "" "$(idle_in_progress "$cl_idle" "" "" "$cl_now" "$(printf '\t51\n')" "" "$((cl_now - 100))")"
eq "a unit member with a branch of its own is never idle, however long the round has run" "" "$(idle_in_progress "$cl_idle" "" "$(printf '1780000000\torigin/issue-51\n')" "$cl_now" "$(printf '\t51\n')" "" "$((cl_now - 1000))")"
# A bundle's agent works one branch, named for its first issue: the other members are not idle while it is at work (#4904).
cl_b4=$(printf 'issue\t61\tWater the beds\tstate:in-progress\t2026-11-21T08:00:00Z\t\nissue\t62\tTint the beds\tstate:in-progress\t2026-11-21T08:00:00Z\t\nissue\t63\tName the beds\tstate:in-progress\t2026-11-21T08:00:00Z\t\nissue\t64\tCount the beds\tstate:in-progress\t2026-11-21T08:00:00Z\t\n')
cl_bu=$(printf '\t61 62 63 64\n')
eq "the other issues of a bundle with a branch for its first are not idle" "" "$(idle_in_progress "$cl_b4" "" "$(printf '1780000000\torigin/issue-61\n')" "$cl_now" "$cl_bu" "" "$((cl_now - 3000))")"
eq "nor while its one pull request closes only the first" "" "$(idle_in_progress "$cl_b4" "$(printf '7\tno\t61\n')" "" "$cl_now" "$cl_bu" "" "$((cl_now - 3000))")"
eq "a bundle with no branch and no pull request at all is idle past the grace" "61 62 63 64" "$(idle_in_progress "$cl_b4" "" "" "$cl_now" "$cl_bu" "" "$((cl_now - 3000))" | tr '\n' ' ' | sed 's/ $//')"
cl_part=$(printf 'issue\t62\tTint the beds\tstate:in-progress\t2026-11-21T08:00:00Z\t\nissue\t63\tName the beds\tstate:in-progress\t2026-11-21T08:00:00Z\t\n')
eq "when part of a bundle landed, the rest are set back as landed, never as nobody on it" "stale	62	ready		Tint the beds	landed
stale	63	ready		Name the beds	landed" "$(idle_stale_lines "$cl_part" "62 63 " "" "$cl_bu")"
eq "a whole bundle nobody works is still said as idle" "stale	61	ready		Water the beds	idle" "$(idle_stale_lines "$(printf 'issue\t61\tWater the beds\tstate:in-progress\t2026-11-21T08:00:00Z\t\n')" "61 " "" "$(printf '\t61\n')")"
eq "one touched a minute ago is still starting" "" "$(idle_in_progress "$(printf 'issue\t51\tAdd a rain sensor\tstate:in-progress\t2026-11-21T09:59:00Z\t\n')" "" "" "$cl_now" "")"
# A leftover filed In progress with nobody on it (no claim, branch or pull request), ten minutes old, is planned as ready (#2365).
cl_ten=$(printf 'issue\t52\tCheck the rain sensor wiring\tstate:in-progress\t2026-11-21T09:50:00Z\t\n')
eq "one ten minutes old with nobody on it is idle after the short grace" "52" "$(idle_in_progress "$cl_ten" "" "" "$cl_now" "" 300)"
eq "the plan sets an idle issue with no claim right, with a line naming it" "stale	52	ready		Check the rain sensor wiring	idle" "$(idle_stale_lines "$cl_ten" "52 " "")"
eq "an idle issue that holds a claim is left alone" "" "$(idle_stale_lines "$cl_ten" "52 " "52 ")"
eq "the stale line says so in plain words" "stale: #52 \"Check the rain sensor wiring\" was In progress with no claim, no branch and no pull request, so nobody is on it; it is back to Ready and planned as ready work." "$(stale_say "$(idle_stale_lines "$cl_ten" "52 " "")")"
eq "the plan reads idle issues as stale before it plans" "1" "$(grep -c 'idle_freed' "$root/scripts/drive/plan.sh")"
eq "a side branch named for a change is no commit on an issue's branch" "51" "$(idle_in_progress "$cl_idle" "" "$(printf '1780000000\torigin/fixside/pr-51\n')" "$cl_now" "")"
eq "plan.sh keeps an idle issue out of what is running" "2" "$(grep -c 'held_only \$idle' "$root/scripts/drive/plan.sh")"
# A claim is not live for hours on its own word: idle_claimed checks the run it names too, not only the
# four-hour TTL and an explicit release (#2328, widened by #2451 to the plan's own look).
. "$root/scripts/drive/claim-lib.sh"
. "$root/scripts/drive/taken-lib.sh"
cle_dir=$(mktemp -d); mkdir -p "$cle_dir/bin"
cat > "$cle_dir/bin/gh" <<'IDLEGH'
#!/bin/sh
[ "$1" = auth ] && exit 0
shift; method=GET; url=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) n=${url#*issues/}; n=${n%%/*}; cat "$FAKE/comments-$n" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/actions/runs/"*) rid=${url##*/}; awk -F'\t' -v r="$rid" '$1 == r { print $2 }' "$FAKE/runs" 2>/dev/null ;;
esac
IDLEGH
chmod +x "$cle_dir/bin/gh"
cle_now=$(date +%s)
printf '901\t%s\tClaim: drive-5\t555\n' "$((cle_now - 60))" > "$cle_dir/comments-61"
: > "$cle_dir/runs"
eq "a claim naming a run still going is live, so the issue is claimed" "61 " "$(FAKE="$cle_dir" PATH="$cle_dir/bin:$PATH" idle_claimed 61)"
printf '555\tcompleted\n' > "$cle_dir/runs"
eq "the same claim, its run now ended, is not live, with no four-hour wait" "" "$(FAKE="$cle_dir" PATH="$cle_dir/bin:$PATH" idle_claimed 61)"
# #3876: a claim read that failed, or was not made because the look ran late, is not no claim: the issue is read as claimed.
eq "a claim read that fails reads as claimed, never as nobody on it" "61 " "$(gh() { return 1; }; idle_claimed 61)"
eq "a look that could not read its drive issue, or ran late, or left a read unmade, sets nothing right" "no no no yes" "$( . "$root/scripts/drive/plan-bound-lib.sh"; . "$root/scripts/drive/issue-reads-lib.sh"; . "$root/scripts/drive/plan-read-lib.sh"; . "$root/scripts/drive/plan-order-lib.sh"
  ir_dir=$(mktemp -d); printf '%s ' "$(plan_may_settle no)" "$(PLAN_SECONDS=150; unset SECONDS; plan_tick() { plan_el=120; }; plan_may_settle yes)" "$(: > "$ir_dir/late.$$"; plan_may_settle yes)" "$(rm -f "$ir_dir/late.$$"; plan_may_settle yes)" | sed 's/ $//')"
eq "the plan says so in one plain line and frees nothing then" "1 1" "$(grep -c 'plan_may_settle "\$plan_drive_read")" = yes \] || { plan_settle_note; stale=""; }' "$root/scripts/drive/plan.sh") $( . "$root/scripts/drive/plan-order-lib.sh"; plan_settle_note | grep -c 'left every issue in progress as it was')"
# The settle step speaks only for an issue the pull request's body names.
eq "the settle step comments only on an issue the pull request names" "1" "$(grep -c "grep -qx \"\$sm_n\"; then" "$root/templates/scripts/ci/queue/settle.sh")"
# The stall line counts what waits on the builder's read.
cl_hold=$(printf 'hold 1\tA\tIts pull request (#9) is held for your read; no agent is started on it\nhold 2\tB\tIts pull request (#9) is held for your read; no agent is started on it\nhold 3\tC\tWaits for “Frost alerts” to land first, since it changes the same files\n')
eq "a stall says how many wait on a read of a held change" "stall: every ready issue is held (3), and 2 of them wait on your read of a held change" "$(stall_note "$cl_hold" 4)"
eq "a stall with nothing waiting on a read still says so" "stall: every ready issue is held (1), and nothing in it waits on you" "$(stall_note "$(printf 'hold 3\tC\tIts area is not known: it names no file\n')" 4)"
# A fix agent whose push is refused leaves its fix where the next agent finds it.
eq "the side branch is named for the change and is never an issue branch" "fixside/pr-318" "$(fix_side_branch 318)"
eq "a refusal by the project's check before a push is told apart" "check" "$(fix_push_refusal_kind 'PreToolUse:Bash hook error: require-local-checks refused the push')"
eq "a refusal by GitHub is told apart" "github" "$(fix_push_refusal_kind ' ! [remote rejected] issue-318 -> issue-318 (protected branch)')"
eq "anything else is unknown" "unknown" "$(fix_push_refusal_kind 'something odd')"
cl_note=$(fix_side_note 318 check 2301)
eq "the note's first line names what the push waits on and the side branch" "Fix waits: #2301 | side: fixside/pr-318" "$(printf '%s\n' "$cl_note" | sed -n 1p)"
eq "and says in words who refused" "1" "$(printf '%s\n' "$cl_note" | grep -c "the project's own check before a push refused it")"
eq "the next agent reads what it waits on from the comments" "2301" "$(fix_side_waits "$(printf 'Looked at this.\n%s\n' "$cl_note")")"
fs_status='<!-- sipnship-status -->\n<!-- sipnship-entry Dec 29, 9:00 AM -->\nFix waits: #2400 | side: fixside/pr-318\n\n<!-- sipnship-earlier -->\n<!-- sipnship-entry Dec 28, 9:00 AM -->\nFix waits: #2301 | side: fixside/pr-318'
eq "inside a status note the newest wait is the one read" "2400" "$(fix_side_waits "$(left_comment_lines "$fs_status")")"
eq "a wait whose words were trimmed is read from its hidden mark" "2301" "$(fix_side_waits "$(printf '%s\n' "$cl_note" | grep '^<!--')")"
eq "so is a failed merge" "yes" "$(fix_side_failed "$(fix_side_failed_note fixside/pr-318 | grep '^<!--')")"
eq "a change that ended removes its side branch" "remove" "$(fix_side_action merged open)"
eq "what it waited on landing merges it" "merge" "$(fix_side_action open closed)"
eq "still waiting waits" "wait" "$(fix_side_action open open)"
eq "a failed merge is said once" "yes no" "$(fix_side_failed "$(fix_side_failed_note fixside/pr-318)") $(fix_side_failed 'nothing')"
fs_dir=$(mktemp -d); mkdir -p "$fs_dir/bin"
cat > "$fs_dir/bin/gh" <<'FSEOF'
#!/bin/sh
echo "$*" >> "$FS_LOG"
case "$*" in
  "auth status") exit 0 ;;
  *matching-refs/heads/fixside/*) printf 'refs/heads/fixside/pr-318\nrefs/heads/fixside/pr-319\nrefs/heads/fixside/pr-320\n' ;;
  *pulls/318*) printf 'open\tfalse\tissue-318\n' ;;
  *pulls/319*) printf 'closed\tfalse\tissue-319\n' ;;
  *pulls/320*) printf 'open\tfalse\tissue-320\n' ;;
  *issues/318/comments*) printf 'Fix waits: #2301 | side: fixside/pr-318\n' ;;
  *issues/320/comments*) printf 'Fix waits: #2400 | side: fixside/pr-320\n' ;;
  *issues/2301*) printf 'closed\n' ;;
  *issues/2400*) printf 'open\n' ;;
esac
exit 0
FSEOF
chmod +x "$fs_dir/bin/gh"
FS_LOG="$fs_dir/log"; export FS_LOG
fs_out=$(PATH="$fs_dir/bin:$PATH" sh "$root/scripts/drive/fix-side.sh" --apply 2>&1)
eq "fix-side.sh merges a fix whose wait landed into the change's branch" "1" "$(grep -c 'POST .*repos/{owner}/{repo}/merges -f base=issue-318 -f head=fixside/pr-318' "$fs_dir/log")"
eq "and removes its side branch" "1" "$(grep -c 'DELETE .*git/refs/heads/fixside/pr-318' "$fs_dir/log")"
eq "a side branch of a closed change is removed without a merge" "1 0" "$(grep -c 'DELETE .*git/refs/heads/fixside/pr-319' "$fs_dir/log") $(grep -c 'head=fixside/pr-319' "$fs_dir/log")"
eq "one still waiting is left alone, and says what for" "1 0" "$(printf '%s
' "$fs_out" | grep -c 'waits for #2400 to land') $(grep -c 'head=fixside/pr-320' "$fs_dir/log")"
eq "fix-owed.sh leaves a change with a waiting side branch to fix-side.sh" "1" "$(grep -c 'fo_sides" | grep -qx "refs/heads/$(fix_side_branch' "$root/scripts/drive/fix-owed.sh")"
eq "the wake check frees side branches before it looks for red changes" "1" "$(grep -c 'fix-side.sh' "$root/scripts/drive/wake-check.sh")"
# A round is over when every issue it took is settled, not when its pull requests merge (#2128).
. "$root/scripts/drive/settle-lib.sh"
st_comments=$(printf '2026-11-21T08:00:00Z\tmaya-drive\t<!-- sipnship-proposal {"status":"started","units":[{"issues":[31,32],"areas":[],"pr":61}],"held":[]} -->\n')
eq "a merged pull request closed one issue and left one: the left one is unsettled" "32" "$(settle_candidates "$st_comments" '' "$(printf '32\tready\tno\n')")"
eq "an issue waiting on the owner or blocked is settled" "" "$(settle_candidates "$st_comments" '' "$(printf '32\twaiting-on-owner\tno\n31\tblocked\tno\n')")"
eq "an issue noted as settled since the round began is settled" "" "$(settle_candidates "$st_comments" '' "$(printf '32\tready\tyes\n')")"
eq "while the unit's pull request is open nothing is unsettled yet" "" "$(settle_candidates "$st_comments" "$(printf '61\n')" "$(printf '32\tready\tno\n')")"
eq "the round is running while an issue is unsettled" "32" "$(running_round "$st_comments" '' '' '' "$(settle_candidates "$st_comments" '' "$(printf '32\tready\tno\n')")")"
eq "the round ends once the second is settled" "" "$(running_round "$st_comments" '' '' '' "$(settle_candidates "$st_comments" '' "$(printf '32\tready\tyes\n')")")"
eq "the Work tab says what the last step is" "settling 2 issues" "$(settling_say "$(printf '32\n33\n')")"
eq "and says nothing when none is left" "" "$(settling_say '')"
eq "approval.sh settles first, in the same run" "1" "$(grep -c 'settle-round.sh' "$root/scripts/drive/approval.sh")"
# #4884: an issue a person reopened after the round began is not closed again because a landed change once named it, whatever
# "Left:" note it still carries; one nobody reopened is settled as before. Through settle-round.sh, against a stand-in gh.
sr_dir=$(mktemp -d); mkdir -p "$sr_dir/bin" "$sr_dir/proj"
cat > "$sr_dir/bin/gh" <<'SREOF'
#!/bin/sh
echo "$*" >> "$SR_LOG"
case "$*" in
  *issues/32/events*) echo 1 ;;
  *issues/34/events*) echo 0 ;;
  *issues/3[24]/comments*) case "$*" in *Settled:*) echo 0 ;; *) printf 'Left: the mulch rows\\n' ;; esac ;;
  *issues/32*) printf '32\tready\n' ;;
  *issues/34*) printf '34\tready\n' ;;
esac
exit 0
SREOF
chmod +x "$sr_dir/bin/gh"
printf '2026-11-21T08:00:00Z\tmaya-drive\t<!-- sipnship-proposal {"status":"started","units":[{"issues":[32,34],"areas":[],"pr":61}],"held":[]} -->\n' > "$sr_dir/comments"
: > "$sr_dir/open"; SR_LOG="$sr_dir/log"; export SR_LOG
(cd "$sr_dir/proj" && PATH="$sr_dir/bin:$PATH" sh "$root/scripts/drive/settle-round.sh" "$sr_dir/comments" "$sr_dir/open" >/dev/null 2>&1)
eq "an issue reopened since the round began is never read for a note to close it by" "0" "$(grep -c 'issues/32/comments.*gsub' "$sr_dir/log")"
sr_iso=$(grep -o 'sipnship-settled [^ ]* -->' "$sr_dir/log" | head -n 1)
eq "the step that reads a Settled note back looks for the round's hidden mark, inside any comment" "yes" "$([ -n "$sr_iso" ] && grep -q 'issues/34/comments.*contains.*sipnship-settled' "$sr_dir/log" && echo yes || echo no)"
. "$root/tests/plan-ready-case.sh"
bn_row=$(prc_row 58 'Water the herbs' 'The herb bed.')
# bn_read NOTES: "held" when the plan holds the issue for what those notes say of rounds that built nothing, else "placed".
bn_read() { bn_out=$(plan_case "$bn_row" '' "$(printf "$1")"); case "$bn_out" in *"it said: the beds are done"*) echo held ;; 58*) echo placed ;; *) echo "$bn_out" ;; esac; }
eq "the plan passes over the status note, a claim and a settled note when it reads for rounds that built nothing" "held" "$(bn_read 'Nothing was built here: the beds are done\n<!-- sipnship-status -->\nClaim: 9-1\nSettled: the beds')"
eq "and a person's word after the round ends the run" "placed" "$(bn_read 'Nothing was built here: the beds are done\nCan you also water the herbs?\nClaim: 9-1')"
eq "an issue nobody reopened is settled as before" "1" "$(grep -c 'issues/34/comments.*gsub' "$sr_dir/log")"
eq "and nothing closes the reopened one" "0" "$(grep -c 'issues/32.*state=closed' "$sr_dir/log")"
# What is left of Maya's "Water the dry beds" (51) is filed with its Touches line, and the note on 51 names only the new issue (#6603).
sl_dir=$(mktemp -d); mkdir -p "$sl_dir/bin" "$sl_dir/proj/scripts"
cat > "$sl_dir/bin/gh" <<'SREOF'
#!/bin/sh
case "$*" in
  *issues/51/events*) echo 0 ;;
  *issues/51/comments*) case "$*" in *Settled:*) echo 0 ;; *) printf 'Left: the mulch rows\n' ;; esac ;;
  *"issues/51 --jq .body"*) printf 'Touches: beds/water.txt\n\nWater the dry beds.\n' ;;
  *"issues/51 --jq .title"*) echo "Water the dry beds" ;;
  *issues/51*) printf '51\tready\n' ;;
esac
exit 0
SREOF
cat > "$sl_dir/proj/scripts/issue-open.sh" <<'SREOF'
#!/bin/sh
cp "$2" "$SL_BODY"
echo "Filed issue #52 (fallback message, https://github.com/apps/example/installations/new)"
SREOF
chmod +x "$sl_dir/bin/gh"
printf '2026-11-21T08:00:00Z\tmaya-drive\t<!-- sipnship-proposal {"status":"started","units":[{"issues":[51],"areas":[],"pr":62}],"held":[]} -->\n' > "$sl_dir/comments"
: > "$sl_dir/open"; SL_BODY="$sl_dir/body"; export SL_BODY
(cd "$sl_dir/proj" && PATH="$sl_dir/bin:$PATH" sh "$root/scripts/drive/settle-round.sh" "$sl_dir/comments" "$sl_dir/open" >/dev/null 2>&1)
eq "the issue filed for what is left opens with the original's Touches line" "Touches: beds/water.txt" "$(head -n 1 "$sl_dir/body" 2>/dev/null)"
eq "the note on the closed issue names only the new issue" "Settled: what is left is filed as its own issue (#52), and this one is closed." "$(head -n 1 "$sl_dir/proj/.scratch/drive/settle-51-note.md" 2>/dev/null)"
# Maya's rooftop-garden app: the look closed "Water the dry beds" (32) and filed 40 for what was left; the approval starts 40, not 32 (#6295).
sw_t=$(printf '\t'); sw_moved=$(mktemp); printf '32\t40\n33\t\n' > "$sw_moved"
eq "a build for an issue the look closed starts the issue filed for what was left" "dispatch 40${sw_t}areas: beds" "$(settle_swap_dispatches "dispatch 32${sw_t}areas: beds" "$sw_moved")"
eq "the other issues of its unit stay" "dispatch 31 40" "$(settle_swap_dispatches "dispatch 31 32" "$sw_moved")"
eq "an issue closed with nothing left is dropped and said" "held: issue #33 is not started: it was closed in this look with nothing left to build" "$(settle_swap_dispatches "dispatch 33" "$sw_moved")"
eq "other goals and untouched dispatches pass as they are" "merge-main 5
dispatch 34" "$(settle_swap_dispatches "merge-main 5
dispatch 34" "$sw_moved")"
eq "with nothing closed, nothing changes" "dispatch 32" "$(settle_swap_dispatches "dispatch 32" /dev/null)"
# The round file handed to publishing names no issue the look closed (#6358).
sw_rf=$(mktemp); printf 'status: proposed\nunit: 31 32 | areas: beds\nunit: 33 | areas: pots\nunit: 34 | areas: sun\nlooked: 3\n' > "$sw_rf"
settle_swap_round_file "$sw_rf" "$sw_moved"
eq "the round file swaps a closed issue for the one filed, and drops a unit with nothing left" "status: proposed
unit: 31 40 | areas: beds
unit: 34 | areas: sun
looked: 3" "$(cat "$sw_rf")"
eq "approval.sh swaps the round file too" "1" "$(grep -c 'settle_swap_round_file' "$root/scripts/drive/approval.sh")"
rm -f "$sw_moved" "$sw_rf"
block_end
