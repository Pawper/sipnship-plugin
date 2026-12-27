section 'a change that is paused, held, a draft or conflicting is never proposed for landing (drive, #4180)'
. "$root/hooks/scripts/board-checks-lib.sh"; . "$root/scripts/drive/round-lib.sh"; . "$root/scripts/drive/plan-green-lib.sh"
. "$root/scripts/drive/drive-lib.sh"; . "$root/scripts/drive/open-change-lib.sh"; . "$root/scripts/drive/pr-read-lib.sh"
# Maya's rooftop-garden app, seven open changes, every one with green checks: 41 paused by a person, 42 held for her read,
# 43 plain, 44 paused and conflicting, 45 conflicting and nobody on it, 46 a draft, 47 a draft that also conflicts.
# The real read of the open pull requests runs with a gh that answers from one recorded list and one recorded graph read;
# nothing is asked of GitHub, started, posted or kept.
pp_dir=$(mktemp -d); mkdir -p "$pp_dir/bin"
cat > "$pp_dir/bin/gh" <<'PPGH'
#!/bin/sh
printf '%s\n' "$*" | cut -c1-100 >> "$PP_CALLS"
case "$*" in
  *graphql*) cat "$PP_GQL" ;;
  *"pulls?state=open"*)
    printf '41\037water\037sha41\037queue:paused\037\0371\037\n42\037frost\037sha42\037queue:hold\037\0372\037\n43\037tint\037sha43\037\037\0373\037\n'
    printf '44\037rain\037sha44\037queue:paused\037\0374\037\n45\037seeds\037sha45\037\037\0375\037\n46\037bees\037sha46\037\037\0376\037\n47\037mulch\037sha47\037\037\0377\037\n' ;;
  *) exit 1 ;;
esac
PPGH
chmod +x "$pp_dir/bin/gh"
{ for pp_n in 41 42 43 44 45 46 47; do
    case $pp_n in 44|45|47) pp_s=dirty ;; *) pp_s=clean ;; esac
    case $pp_n in 46|47) pp_d=draft ;; *) pp_d= ;; esac
    printf 'PR\t%s\tsha%s\t%s\t1700000000\t%s\n' "$pp_n" "$pp_n" "$pp_s" "$pp_d"
  done; } > "$pp_dir/gql"
# pp_board: the plan's snapshot of Maya's board after the real read, then what the round proposes and says.
pp_board() { : > "$pp_dir/calls"; (cd "$pp_dir" && PP_GQL="$pp_dir/gql" PP_CALLS="$pp_dir/calls" PATH="$pp_dir/bin:$PATH" SIPNSHIP_HOME="$pp_dir/home" sh -c '
  root=$1; here=$root/scripts/drive; . "$root/hooks/scripts/lib.sh"; . "$root/hooks/scripts/board-checks-lib.sh"
  for f in drive-lib round-lib round-words-lib plan-read-lib plan-green-lib look-cache-lib claim-lib held-running-lib open-change-lib pr-read-lib; do . "$here/$f.sh"; done
  service_plan_reads() { :; }; main_finished_checks() { :; }; PLAN_WAITING=${PP_WAIT:-}
  tab=$(printf "\t"); us=$(printf "\037")
  snapshot=$(for n in 41 42 43 44 45 46 47; do printf "pr\t%s\tChange %s\tgreen\tmergeable\tapp\n" "$n" "$n"; done)
  read_open_pull_requests >/dev/null 2>&1
  round=$(propose_round "$snapshot" 2 5 2); round=$(held_green_line "$round" "$snapshot"); round=$(say_every_pr "$round" "$snapshot")
  printf "%s\n" "$round"' sh "$root"); }
pp_out=$(pp_board)
pp_goal() { printf '%s\n' "$pp_out" | grep -E "^(merge|merge-batch|merge-main|fix-pr|drain) " | cut -d"$(printf '\t')" -f1 | tr '\n' ','; }
eq "only the plain change is proposed for landing; the conflicting one nobody is on is brought up to date" "merge 43,merge-main 45," "$(pp_goal)"
eq "a paused, a held and a draft change are in no landing, drain or fix goal" "0" "$(printf '%s\n' "$pp_out" | grep -E '^(merge|merge-batch|merge-main|fix-pr|drain) ' | grep -cE '(^| )(41|42|44|46|47)([ ,]|	|$)')"
eq "the paused green change is said once, with why, in a builder's words" "held 41 44: green, paused by a person, so it waits until it is resumed" "$(printf '%s\n' "$pp_out" | grep '^held 41')"
eq "the held one keeps its wording" "held 42: green, waiting for the builder's read" "$(printf '%s\n' "$pp_out" | grep '^held 42')"
eq "the draft is said once, as a draft" "held 46 47: green, a draft, so it waits until it is ready for review" "$(printf '%s\n' "$pp_out" | grep '^held 46')"
eq "a paused change and a draft that also conflict are named on their group line, and neither is sent an agent to bring main in" "0 0" "$(printf '%s\n' "$pp_out" | grep -c "^merge-main 44") $(printf '%s\n' "$pp_out" | grep -c "^merge-main 47")"
eq "every change has exactly one line" "1 1 1 1 1 1 1" "$(for n in 41 42 43 44 45 46 47; do printf '%s\n' "$pp_out" | grep -cE "^[a-z-]+ ([0-9 ]* )?$n([ :	]|$)" | tr '\n' ' '; done | sed 's/ $//')"
eq "no call beyond the one list and the one graph read: nothing asked per change" "2" "$(grep -c "^api " "$pp_dir/calls")"
# Held through its waiting issue (#5901): the plain change (43) and the conflicting one (45) carry no hold label, and
# the issues they close (3 and 5) wait on the builder.
pp_out=$(PP_WAIT='3 5 ' pp_board)
eq "a change whose closing issue waits on the builder is in no landing and no merge-main goal, with no hold label on it" "" "$(pp_goal)"
eq "...it is listed as held for the builder's read" "held 42 43 45: green, waiting for the builder's read" "$(printf '%s\n' "$pp_out" | grep '^held 42')"
mkdir -p "$pp_dir/.scratch/queue"; printf '43\n' > "$pp_dir/.scratch/queue/rush.list"
pp_out=$(PP_WAIT='3 5 ' pp_board)
eq "...but one the builder pressed Land on is landed, as the queue lands it" "merge 43," "$(pp_goal)"
rm -rf "$pp_dir/.scratch/queue"
pp_out=$(pp_board)
# The landing line the queue acts on, as plan.sh reads it: the paused, the held and the draft are never among the green changes it counts.
pp_snap=$(for n in 41 42 43 44 45 46 47; do printf 'pr\t%s\tChange %s\tgreen\tmergeable\tapp\n' "$n" "$n"; done)
eq "plan.sh counts for a drain only the green changes nobody left alone" "1" "$(grep -c '\$1 == "pr" \&\& \$4 == "green" \&\& \$5 == "mergeable" \&\& \$8 != "yes"' "$root/scripts/drive/plan.sh")"
# Every kind of left-alone change, at the round's own awk: held_by is unchanged, so what was held for the read still is.
eq "a red change paused on purpose keeps its own wording and is still waiting, never owed a fix" "1 0" "$(propose_round "$(printf 'pr\t83\tFrost\tred\tmergeable\tapp\t1\tno\tno\tpaused\tnone\n')" 2 4 2 | grep -c '^busy 83.*paused on purpose') $(propose_round "$(printf 'pr\t83\tFrost\tred\tmergeable\tapp\t1\tno\tno\tpaused\tnone\n')" 2 4 2 | grep -c '^fix-pr')"
. "$root/scripts/drive/held-running-lib.sh"
# The in-progress issue of a change left alone takes no slot (#4819). Maya's app: seven ready issues, issue 91 In progress on change 41.
ls_snap=$(printf 'issue\t91\tWater the beds\tin-progress\tno\n'; for ls_n in 1 2 3 4 5 6 7; do printf 'issue\t%s\tTask %s\tready\tno\n' "$ls_n" "$ls_n"; done)
ls_dispatches() { printf '%s\n' "$1" | grep -c '^dispatch '; }
eq "with a limit of 5 and one in-progress issue on a paused change, five start and the round says why" "5 1" "$(ls_dispatches "$(LEFT_ALONE_ISSUES=' 91 ' propose_round "$ls_snap" 5 5 2)") $(LEFT_ALONE_ISSUES=' 91 ' propose_round "$ls_snap" 5 5 2 | grep -c '^note: 1 in-progress issue sits on a change left alone')"
eq "the same issue on a change nobody left alone takes its slot: four start, no note" "4 0" "$(ls_dispatches "$(LEFT_ALONE_ISSUES='' propose_round "$ls_snap" 5 5 2)") $(LEFT_ALONE_ISSUES='' propose_round "$ls_snap" 5 5 2 | grep -c '^note: .*left alone')"
eq "an issue closed by a left-alone change and by a live one still takes its slot" "92" "$(only_left_alone '91,92,93,' '91,93,' | tr '\n' ' ' | sed 's/ $//')"
