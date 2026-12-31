section 'the plan reads its settings in Node and replays a recorded look (drive)'
. "$root/scripts/drive/plan-settings-lib.sh"
. "$root/scripts/drive/plan-record-lib.sh"
. "$root/scripts/drive/round-lib.sh"
sn_t=$(printf '\t')
sn_d=$(mktemp -d); mkdir -p "$sn_d/proj/.claude" "$sn_d/proj/.scratch" "$sn_d/bin"
printf '%s\n' '{"runners": 3, "maxAgents": 6, "queueLogGlob": "logs/*.log",' ' "ownerDecisions": ["prices", "holders to ask"],' ' "priorities": ["beds: it waters the garden", "frost"], "unitsPerRound": 4}' > "$sn_d/proj/.claude/project-drive.json"
sn_read() { ( cd "$1" && here="$root/scripts/drive"; runners_cap=0; max_agents=4; max_minutes=90; plan_settings '' || exit 1
  printf '%s|%s|%s|%s|%s|%s|%s' "$runners_cap" "$max_agents" "$max_minutes" "$queue_glob" "$(printf '%s' "$owner_phrases" | tr '\n' ';')" "$(printf '%s' "$priorities" | tr '\n\t' ';=')" "$(setting "$settings" unitsPerRound)" ); }
eq "the settings come from the project's file, each where the plan keeps it" "3|6|90|logs/*.log|prices;holders to ask|beds=it waters the garden;frost=|4" "$(sn_read "$sn_d/proj")"
eq "a project with no file keeps the plan's own figures" "0|4|90||||2" "$(sn_read "$sn_d")"
eq "a choice left empty stays empty, never its own name" "" "$(cd "$sn_d" && here="$root/scripts/drive"; plan_settings '' && setting "$settings" dispatchModel)"
# A recorded look: the answers of gh are kept, and given back with no gh reached.
printf '#!/bin/sh\necho "beds: $*"; exit 3\n' > "$sn_d/bin/gh"; chmod +x "$sn_d/bin/gh"
sn_run() { ( cd "$sn_d/proj" && PATH="$sn_d/bin:$PATH" PLAN_RECORD=.scratch/look PLAN_REPLAY=${1:-}; export PATH PLAN_RECORD PLAN_REPLAY; plan_record_start "$root/scripts/drive"; gh api beds; printf ' %s' $?; plan_record facts 'issue 1' ); }
eq "recording passes the call on and hands back its answer" "beds: api beds
 3" "$(sn_run)"
printf '#!/bin/sh\necho reached\n' > "$sn_d/bin/gh"
eq "replayed, the answer is the recorded one and gh is not reached" "beds: api beds
 3" "$(sn_run yes)"
eq "the board facts are kept beside the answers" "issue 1" "$(cat "$sn_d/proj/.scratch/look/facts")"
eq "a request never recorded fails" "1" "$( cd "$sn_d/proj" && PLAN_RECORD="$sn_d/proj/.scratch/look" PLAN_REPLAY=yes sh "$root/scripts/drive/record-gh/gh" api frost >/dev/null 2>&1; echo $? )"
eq "a folder outside .scratch/ is refused, and nothing is made" "plan: PLAN_RECORD must be a folder under .scratch/, so nothing is recorded|no" "$( cd "$sn_d/proj" && PLAN_RECORD=look; plan_record_start "$root/scripts/drive" 2>&1 | tr -d '\n'; printf '|'; [ -d look ] && echo yes || echo no )"
eq "a bare name is never taken for the real gh, so the recording cannot call itself" "127" "$( cd "$sn_d/proj" && PLAN_RECORD="$sn_d/proj/.scratch/look" SIPNSHIP_RECORD_GH=gh timeout 20 sh "$root/scripts/drive/record-gh/gh" api frost >/dev/null 2>&1; echo $? )"
# A whole look, recorded and replayed: the plan's own gh stands in front of the recording's, never the other way round.
sn_w="$sn_d/look"; mkdir -p "$sn_w/bin" "$sn_w/.scratch"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/calls"\n' "$sn_w" > "$sn_w/bin/gh"; chmod +x "$sn_w/bin/gh"
printf 'issue\t12\tPlant the herbs\tstate:ready\t2026-11-13T20:00:00Z\tb\n' > "$sn_w/facts.tsv"
sn_look() { ( cd "$sn_w" && PATH="$sn_w/bin:$PATH" PLAN_SECONDS=150 PLAN_SOFT_SECONDS=100000 PLAN_LATE_SECONDS=100000 PLAN_PUBLISH=no SIPNSHIP_WORKFLOW_MODELS= PLAN_RECORD=.scratch/rec timeout 150 sh "$root/scripts/drive/plan.sh" --dry-run --fast --facts "$sn_w/facts.tsv" 2>/dev/null ) | grep -E '^(dispatch|stop:)'; }
sn_first=$(sn_look); sn_calls=$(grep -c . "$sn_w/calls")
sn_again=$(cd "$sn_w" && PATH="$sn_w/bin:$PATH" PLAN_SECONDS=150 PLAN_SOFT_SECONDS=100000 PLAN_LATE_SECONDS=100000 timeout 150 sh "$root/scripts/drive/replay-look.sh" .scratch/rec --fast 2>/dev/null | grep -E '^(dispatch|stop:)')
eq "a recorded look reaches the real gh once a request, never itself" "yes" "$([ "$sn_calls" -gt 0 ] && [ "$sn_calls" -lt 60 ] && echo yes || echo "$sn_calls calls")"
eq "replayed, it proposes the same, and the real gh is not reached" "yes $sn_calls" "$([ -n "$sn_first" ] && [ "$sn_first" = "$sn_again" ] && echo yes || printf '%s / %s' "$sn_first" "$sn_again") $(grep -c . "$sn_w/calls")"
# Node code starts the same stand-in by name, with sh: Windows cannot start a script found on the path.
printf '#!/bin/sh\nprintf "stand-in %%s" "$*"\n' > "$sn_d/bin/stand-in"
eq "the Node door starts the stand-in named in SIPNSHIP_GH" "stand-in api beds" "$(SIPNSHIP_GH="$sn_d/bin/stand-in" node -e 'process.stdout.write(require(process.argv[1]).gh(".", ["api", "beds"]).stdout)' "$root/scripts/drive/gh-program.js")"
