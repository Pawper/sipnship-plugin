section 'job tiers name the models and a trial says if a model fits'
# A builder on another agent fills the coordinator and worker tiers with their own models; the hook, the round and
# the trial all read them (specs/037-any-agent, #4927).
jt_proj=$(mktemp -d)
mkdir -p "$jt_proj/.claude"
printf '{"jobTiers": {"coordinator": "big-local", "worker": "small-local"}}\n' > "$jt_proj/.claude/project-drive.json"
jt_reason() { (cd "$jt_proj" && CLAUDE_PROJECT_DIR="$jt_proj" agent_model_reason "$1" "$2" "$3" "$4"); }
eq "the coordinator tier is read from the settings" "big-local" "$(cd "$jt_proj" && CLAUDE_PROJECT_DIR="$jt_proj" job_tier_model coordinator)"
eq "the worker tier is read from the settings" "small-local" "$(cd "$jt_proj" && CLAUDE_PROJECT_DIR="$jt_proj" job_tier_model worker)"
eq "a lookup on the worker's model passes" "" "$(jt_reason Explore 'Find x' 'Find x' small-local)"
eq "a lookup on the coordinator's model is refused, naming the worker's" "small-local lookup" "$(jt_reason Explore 'Find x' 'Find x' big-local)"
eq "a hard task with no model is refused, naming the coordinator's" "big-local hard" "$(jt_reason general-purpose 'Design the beds' 'Design the watering schedule' '')"
eq "a hard task on the coordinator's model passes" "" "$(jt_reason general-purpose 'Design the beds' 'Design the watering schedule' big-local)"
eq "a hard task on the worker's lighter model passes" "" "$(jt_reason general-purpose 'Design the beds' 'Design the watering schedule' small-local)"
eq "a model named in neither tier is refused" "small-local lookup" "$(jt_reason Explore 'Find x' 'Find x' opus)"
eq "with no tiers named the hook's own names stand" "haiku lookup" "$(cd "$jt_proj" && rm .claude/project-drive.json && CLAUDE_PROJECT_DIR="$jt_proj" agent_model_reason Explore 'Find x' 'Find x' opus)"
printf -- '---\nmodel: x\n---\n/project-drive\n' > "$jt_proj/task.md"
printf '{"jobTiers": {"coordinator": "big-local", "worker": "small-local"}}\n' > "$jt_proj/.claude/project-drive.json"
eq "the round runs on the coordinator's model when none else is named" "wrong: x; the settings name big-local" "$(cd "$jt_proj" && sh "$root/scripts/drive/round-model.sh" --check task.md)"
jt_good="printf PERGOLA; case \$SIPNSHIP_TRIAL_MODEL in *) printf 'tomatoes, basil\\n' > beds.txt;; esac"
eq "a trial of a model that does both tasks passes" "pass: m1 did both tasks exactly" "$(cd "$jt_proj" && sh "$root/scripts/drive/model-trial.sh" --run "$jt_good" m1)"
eq "a trial of a model that chatters fails, saying what" "fail: m2; asked for one word and nothing else, it said more; asked to write beds.txt, it wrote no such file" "$(cd "$jt_proj" && sh "$root/scripts/drive/model-trial.sh" --run 'echo PERGOLA is the word I would say to you today, friend' m2)"
eq "a trial whose command breaks says so" "1" "$(cd "$jt_proj" && sh "$root/scripts/drive/model-trial.sh" --run 'exit 3' m3 | grep -c 'ended with an error')"
eq "a trial has no GitHub sign-in" "pass: m4 did both tasks exactly" "$(cd "$jt_proj" && GH_TOKEN=secret sh "$root/scripts/drive/model-trial.sh" --run 'test -z "$GH_TOKEN" || exit 1; printf PERGOLA; printf "tomatoes, basil\n" > beds.txt' m4)"
rm -rf "$jt_proj"
