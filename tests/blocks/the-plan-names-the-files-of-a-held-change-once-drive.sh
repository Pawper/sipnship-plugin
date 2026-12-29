section 'the plan names the files of a held change once (drive)'
# A ready change held because its files are not known gets one agent to name them (#3759), proposed once until the
# change itself changes. The cases use the plan's own lines: "hold N<TAB>TITLE<TAB>REASON" with a space after hold,
# which is what apply_units writes, and they run the subject under set -e, as a round runs it.
. "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/name-files-lib.sh"
nf_t=$(printf '\t')
nf_dir=$(mktemp -d)
nf_why="Its files are not known: it names none, and the guess spans 3 areas. The agent's turn: name its files on its first line (Touches: PATH PATH) to place it"
nf_round=$(printf 'hold 410\tTidy the app\t%s\nhold 412\tTint the beds\t%s\nhold 9\tSeeds\tAfter: Pots\nstop: everything left waits on what its hold line names; publish the round with each hold and its reason\n' "$nf_why" "$nf_why")
nf_facts=$(printf 'issue\t410\tTidy the app\tstate:ready\t2026-12-04T09:00:00Z\nissue\t412\tTint the beds\tstate:ready\t2026-12-04T10:00:00Z\nissue\t9\tSeeds\tstate:ready\t2026-12-04T08:00:00Z\n')
nf_set_e() { sh -e -c '. "$1/scripts/drive/name-files-lib.sh"; shift; name_files_goals "$@"' sh "$root" "$@"; }  # a round runs these under set -e: a helper that ends non-zero on an ordinary path ends the run
nf_out=$(nf_set_e "$nf_round" 4 0 "$nf_facts" "$nf_dir/none.tsv"); nf_rc=$?
eq "a real round's held issue gets one name-files goal after the round, and the run goes on (set -e)" "name-files 410${nf_t}Tidy the app${nf_t}An agent works out which parts of the app it touches 0" "$(printf '%s\n' "$nf_out" | grep '^name-files') $nf_rc"
eq "the round's own lines stay as they were, in their places, but its closing line says a proposal is ready (#4093)" "$(printf '%s\n' "$nf_round" | sed 's/^stop: everything left waits.*/stop: proposal ready for approval/')" "$(printf '%s\n' "$nf_out" | grep -v '^name-files')"
eq "two held issues start one agent, not two" "1" "$(printf '%s\n' "$nf_out" | grep -c '^name-files')"
eq "a hold behind running work, and a round with no hold, get no goal; an empty round is no failure under set -e" "0 0 0" "$(nf_set_e "$(printf 'hold 9\tSeeds\tAfter: Pots\n')" 4 0 "$nf_facts" "$nf_dir/none.tsv" | grep -c '^name-files') $(nf_set_e "$(printf 'dispatch 411\tWater the beds\n')" 4 0 "$nf_facts" "$nf_dir/none.tsv" | grep -c '^name-files') $(nf_set_e '' 4 0 '' '' | grep -c .)"
eq "an area not known while work runs is named too" "name-files 410" "$(nf_set_e "$(printf "hold 410\tTidy the app\tIts area is not known: it names no file or area, and Water the beds is running. The agent's turn: name its files on its first line to place it (after: 411)\n")" 4 0 "$nf_facts" '' | grep '^name-files' | cut -f1)"
# The builder's limit on agents counts it: the round's dispatches and the agents already working use the limit first.
nf_full=$(printf 'dispatch 411\tWater the beds\ndispatch 413\tSow the seeds\n%s\n' "$nf_round")
eq "no goal when the dispatches fill the limit, one when a place is left" "0 1" "$(nf_set_e "$nf_full" 2 0 "$nf_facts" '' | grep -c '^name-files') $(nf_set_e "$nf_full" 3 0 "$nf_facts" '' | grep -c '^name-files')"
eq "no goal when the agents already working fill it" "0 1" "$(nf_set_e "$nf_round" 2 2 "$nf_facts" '' | grep -c '^name-files') $(nf_set_e "$nf_round" 2 1 "$nf_facts" '' | grep -c '^name-files')"
nf_snap=$(printf 'issue\t11\tWater the beds\tin-progress\nissue\t12\tSeeds\tin-progress\nissue\t13\tTiers\tready\nissue\t14\tPots\tin-progress\npr\t5\tx\tgreen\n')
eq "the agents working are the In progress issues, less the ones held for a read or with nobody on them" "3 1 0" "$(name_files_busy "$nf_snap" '') $(name_files_busy "$nf_snap" '11 14 ') $(name_files_busy '' '')"
# A repeat round: the drive recorded the agent (name-files.sh, goal-seen.sh) with the issue's updated time.
printf 'name-files\t410\t2026-12-04T09:00:00Z\n' > "$nf_dir/seen.tsv"
nf_again=$(nf_set_e "$nf_round" 4 0 "$nf_facts" "$nf_dir/seen.tsv")
eq "a second round proposes no agent for the issue already looked at, and the next held issue gets its turn" "name-files 412" "$(printf '%s\n' "$nf_again" | grep '^name-files' | cut -f1)"
eq "the held issue with an agent on it says so in plain words, nothing for the person to do" "hold 410${nf_t}Tidy the app${nf_t}An agent is working out which parts of the app this touches, so it can be placed; there is nothing for you to do" "$(printf '%s\n' "$nf_again" | grep '^hold 410')"
printf 'name-files\t410\t2026-12-04T09:00:00Z\nname-files\t412\t2026-12-04T10:00:00Z\n' > "$nf_dir/seen2.tsv"
eq "with every held issue looked at, a round proposes none" "0" "$(nf_set_e "$nf_round" 4 0 "$nf_facts" "$nf_dir/seen2.tsv" | grep -c '^name-files')"
printf 'name-files\t410\t2026-12-04T09:00:00Z\nname-files-stuck\t410\t2026-12-04T09:00:00Z\n' > "$nf_dir/stuck.tsv"
eq "an agent that could not tell is said plainly, and proposed no second time" "An agent read this and could not tell which parts of the app it touches; it is placed once its text says so, and looked at again when it changes 0" "$(nf_set_e "$nf_round" 1 0 "$nf_facts" "$nf_dir/stuck.tsv" | grep '^hold 410' | cut -f3) $(nf_set_e "$nf_round" 4 0 "$nf_facts" "$nf_dir/stuck.tsv" | grep -c '^name-files 410')"
nf_moved=$(printf 'issue\t410\tTidy the app\tstate:ready\t2026-12-04T11:30:00Z\nissue\t412\tTint the beds\tstate:ready\t2026-12-04T10:00:00Z\n')
eq "an issue that changed since the agent looked is proposed again, with its old hold words" "name-files 410" "$(nf_set_e "$nf_round" 4 0 "$nf_moved" "$nf_dir/seen.tsv" | grep '^name-files' | cut -f1)"
# The first line the agent writes is the one the plan reads back.
nf_body=$(printf 'Touches: src/\nTidy up the whole app.\n\nSpec: specs/010-work\n')
eq "a first line naming folders too wide is replaced, the rest of the text kept" "Touches: src/beds/tint.ts src/beds/
Tidy up the whole app.

Spec: specs/010-work" "$(touches_first_line "$nf_body" 'src/beds/tint.ts src/beds/')"
eq "a body with another first line keeps it as the second" "Touches: src/beds/
Tidy up the beds." "$(touches_first_line 'Tidy up the beds.' 'src/beds/')"
eq "the plan's own reader finds the files in what was written" "src/beds/,src/beds/tint.ts" "$(listed_files "$(touches_first_line "$nf_body" 'src/beds/tint.ts src/beds/')")"
# name-files.sh run as the drive runs it, with a gh that records what it is asked and can fail.
mkdir -p "$nf_dir/bin" "$nf_dir/work"
cat > "$nf_dir/bin/gh" <<'EOF'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *"-X PATCH"*) [ -z "${NF_FAIL:-}" ] || exit 1; for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$NF_LOG.body" ;; esac; done; echo "$*" >> "$NF_LOG"; exit 0 ;;
  *"--jq .updated_at"*) echo "${NF_UPDATED:-2026-12-04T12:00:00Z}"; exit 0 ;;
  *"--jq"*) printf 'Touches: src/\nTidy up the whole app.\n'; exit 0 ;;
esac
exit 1
EOF
chmod +x "$nf_dir/bin/gh"
nf_run() { (cd "$nf_dir/work" && PATH="$nf_dir/bin:$PATH" NF_LOG="$nf_dir/gh.log" sh -e "$root/scripts/drive/name-files.sh" "$@" 2>&1); }
nf_run 410 src/beds/tint.ts src/beds/ > "$nf_dir/run1.txt"; nf_rc=$?
eq "name-files.sh writes the first line through the issue's own text, and records the issue's updated time" "Touches: src/beds/tint.ts src/beds/
Tidy up the whole app.|name-files-wide${nf_t}410${nf_t}2026-12-04T12:00:00Z|0" "$(cat "$nf_dir/gh.log.body")|$(cat "$nf_dir/work/.scratch/drive/declined.tsv")|$nf_rc"
eq "the record it leaves is the one the plan reads: no second agent, plain words, the next issue's turn" "name-files 412|An agent named files fo" "$(nf_set_e "$nf_round" 4 0 "$(printf 'issue\t410\tTidy the app\tstate:ready\t2026-12-04T12:00:00Z\nissue\t412\tTint the beds\tstate:ready\t2026-12-04T10:00:00Z\n')" "$nf_dir/work/.scratch/drive/declined.tsv" | grep -e '^name-files' | cut -f1)|$(nf_set_e "$nf_round" 4 0 "$(printf 'issue\t410\tTidy the app\tstate:ready\t2026-12-04T12:00:00Z\n')" "$nf_dir/work/.scratch/drive/declined.tsv" | grep '^hold 410' | cut -f3 | cut -c1-23)"
nf_fail=$( (cd "$nf_dir/work" && PATH="$nf_dir/bin:$PATH" NF_LOG="$nf_dir/gh.log" NF_FAIL=1 sh -e "$root/scripts/drive/name-files.sh" 411 src/water/ >/dev/null 2>&1; echo $?) )
eq "a refused write ends non-zero and records nothing" "1 1" "$nf_fail $(grep -c . "$nf_dir/work/.scratch/drive/declined.tsv")"
eq "words that are no path are refused before anything is written, and nothing is recorded" "1 1" "$( (nf_run 411 tidy beds >/dev/null; echo $?) | tail -n 1) $(grep -c . "$nf_dir/work/.scratch/drive/declined.tsv")"
nf_run 412 --cannot-tell > /dev/null
eq "cannot tell leaves the issue as it is and records the stuck kind with the updated time" "name-files-stuck${nf_t}412${nf_t}2026-12-04T12:00:00Z" "$(tail -n 1 "$nf_dir/work/.scratch/drive/declined.tsv")"
# The whole plan, run as a look runs it, on a project whose issues name no file: its own hold lines are the ones the
# goal is read from, so a hold shape the plan does not make shows here. A second plan, with the agent recorded, shows the repeat.
nf_plan() { (cd "$1" && PATH="$1/bin:$PATH" PLAN_BROAD_AREAS=2 PLAN_SECONDS=150 PLAN_SOFT_SECONDS=100000 PLAN_LATE_SECONDS=100000 PLAN_PUBLISH=no timeout 150 sh "$root/scripts/drive/plan.sh" --fast --dry-run --facts "$1/facts.tsv" 2>/dev/null); }
for nf_w in plan1 plan2; do
  mkdir -p "$nf_dir/$nf_w/bin" "$nf_dir/$nf_w/.claude"
  printf '#!/bin/sh\nexit 0\n' > "$nf_dir/$nf_w/bin/gh"; chmod +x "$nf_dir/$nf_w/bin/gh"
  printf 'watering src/water/\nbeds src/beds/\nsun src/sun/\n' > "$nf_dir/$nf_w/.claude/areas.txt"
  printf 'issue\t410\tTidy the app\tstate:ready\t2026-12-04T09:00:00Z\tTidy up\tsrc/\t\nissue\t412\tTint the beds\tstate:ready\t2026-12-04T10:00:00Z\tTint\tsrc/\t\n' > "$nf_dir/$nf_w/facts.tsv"
done
mkdir -p "$nf_dir/plan2/.scratch/drive"; printf 'name-files\t410\t2026-12-04T09:00:00Z\n' > "$nf_dir/plan2/.scratch/drive/declined.tsv"
nf_plan "$nf_dir/plan1" > "$nf_dir/plan1.out" & nf_p1=$!
nf_plan "$nf_dir/plan2" > "$nf_dir/plan2.out" & nf_p2=$!
wait "$nf_p1" "$nf_p2"
eq "the plan proposes one agent for the first held issue, from its own hold lines" "1 1 2" "$(grep -c '^[0-9]*\. name-files 410' "$nf_dir/plan1.out") $(grep -c '^[0-9]*\. name-files' "$nf_dir/plan1.out") $(grep -c '^hold 4' "$nf_dir/plan1.out")"
eq "the whole plan, whose only proposal is the naming agent, closes by saying a proposal is ready (#4093)" "1 0" "$(grep -c '^stop: proposal ready for approval' "$nf_dir/plan1.out") $(grep -c '^stop: everything left waits' "$nf_dir/plan1.out")"
eq "the plan after the agent was recorded: the next issue's turn, and the first says an agent is on it" "1 0 1" "$(grep -c '^[0-9]*\. name-files 412' "$nf_dir/plan2.out") $(grep -c 'name-files 410' "$nf_dir/plan2.out") $(grep -c '^hold 410.*An agent is working out which parts of the app this touches' "$nf_dir/plan2.out")"
eq "plan.sh hands the round its limit, the agents working (the naming agents too), the board and the record" "1" "$(grep -c 'name_files_goals "$round" "$max_agents" "$(name_files_busy "$snapshot" "$held_only $idle" .scratch/drive/declined.tsv "$(date +%s)")" "$facts" .scratch/drive/declined.tsv' "$root/scripts/drive/plan.sh")"
# After the plan names files (#4093): a held line never says an agent is at work when none is, and a naming agent counts toward the limit.
nf_now=1796000000
printf 'name-files\t410\t2026-12-04T09:00:00Z\t%s\n' "$((nf_now - 600))" > "$nf_dir/fresh.tsv"
printf 'name-files\t410\t2026-12-04T09:00:00Z\t%s\n' "$((nf_now - 4000))" > "$nf_dir/gone.tsv"
eq "an agent recorded ten minutes ago is at work: its words stay, no second goal for the issue" "An agent is working out which parts of the app this touches, so it can be placed; there is nothing for you to do|name-files 412" "$(nf_set_e "$nf_round" 4 0 "$nf_facts" "$nf_dir/fresh.tsv" "$nf_now" | grep '^hold 410' | cut -f3)|$(nf_set_e "$nf_round" 4 0 "$nf_facts" "$nf_dir/fresh.tsv" "$nf_now" | grep '^name-files' | cut -f1)"
eq "an agent recorded over an hour ago is gone: the line no longer says one is at work, and the issue is proposed again" "Its files are not known|name-files 410" "$(nf_set_e "$nf_round" 4 0 "$nf_facts" "$nf_dir/gone.tsv" "$nf_now" | grep '^hold 410' | cut -f3 | cut -c1-23)|$(nf_set_e "$nf_round" 4 0 "$nf_facts" "$nf_dir/gone.tsv" "$nf_now" | grep '^name-files' | cut -f1)"
printf 'name-files-wide\t410\t2026-12-04T09:00:00Z\n' > "$nf_dir/wide.tsv"
eq "an agent that named files still too wide to place the issue: the line says so, and no agent is proposed again" "An agent named files for this, but they are still too wide to place it; it is placed once its text names narrower files, and looked at again when it changes|0" "$(nf_set_e "$nf_round" 1 0 "$nf_facts" "$nf_dir/wide.tsv" "$nf_now" | grep '^hold 410' | cut -f3)|$(nf_set_e "$nf_round" 4 0 "$nf_facts" "$nf_dir/wide.tsv" "$nf_now" | grep -c '^name-files 410')"
# Three builders and one naming agent at work with a limit of four: the naming agent is Ready, so only its record counts it.
nf_busy_snap=$(printf 'issue\t11\tWater\tin-progress\nissue\t12\tSeeds\tin-progress\nissue\t14\tPots\tin-progress\nissue\t410\tTidy the app\tready\nissue\t412\tTint the beds\tready\n')
nf_busy=$(name_files_busy "$nf_busy_snap" '' "$nf_dir/fresh.tsv" "$nf_now")
eq "a naming agent at work counts with the builders; one that is gone, or has answered, does not" "4 3 3 3" "$nf_busy $(name_files_busy "$nf_busy_snap" '' "$nf_dir/gone.tsv" "$nf_now") $(name_files_busy "$nf_busy_snap" '' "$nf_dir/wide.tsv" "$nf_now") $(name_files_busy "$nf_busy_snap" '' "$nf_dir/none.tsv" "$nf_now")"
eq "with three builders and one naming agent at work and a limit of four, no further naming agent is proposed" "0" "$(nf_set_e "$nf_round" 4 "$nf_busy" "$nf_facts" "$nf_dir/fresh.tsv" "$nf_now" | grep -c '^name-files 4')"
eq "goal-seen.sh stamps the start of a naming agent with the time, and no other kind" "1 0" "$(grep -c 'name-files) printf .%s.t%s.t%s.t%s.n' "$root/scripts/drive/goal-seen.sh") $(grep -c 'ask-fix) printf' "$root/scripts/drive/goal-seen.sh")"
eq "the skill teaches the first line, the record and the limit, never a comment the plan reads" "0 1 1 1" "$(grep -c 'which the plan reads the same way' "$root/skills/project-drive/SKILL.md") $(grep -c 'name-files.sh" N PATH PATH' "$root/skills/project-drive/SKILL.md") $(grep -c 'goal-seen.sh" name-files N' "$root/skills/project-drive/SKILL.md") $(grep -c 'at most one such' "$root/skills/project-drive/SKILL.md")"
# A look that closed an issue never proposes a goal for it (#6680).
. "$root/scripts/drive/closed-lib.sh"
nf_cl_state() { if [ "$1" = 410 ]; then echo closed; else echo open; fi; }
nf_cl_round=$(printf 'name-files 410\tTidy the app\tAn agent works\ndispatch 412\tTint the beds\tx\nhold 9\tSeeds\tAfter: Pots\n')
eq "a goal for a closed issue is dropped, the rest stay" "dispatch 412|hold 9" "$(ISSUE_STATE_CMD=nf_cl_state drop_closed_goals "$nf_cl_round" | cut -f1 | tr '\n' '|' | sed 's/|$//')"
