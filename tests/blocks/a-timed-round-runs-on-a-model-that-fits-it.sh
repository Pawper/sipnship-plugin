section 'a timed round runs on a model that fits it'
. "$root/scripts/drive/round-model-lib.sh"
rm_nl='
'
eq "a task with a model line has it replaced" "---${rm_nl}name: rounds${rm_nl}model: sonnet${rm_nl}---${rm_nl}/project-drive" "$(round_model_set "---${rm_nl}name: rounds${rm_nl}model: opus${rm_nl}---${rm_nl}/project-drive" sonnet)"
eq "a task with none gets the line last in its frontmatter" "---${rm_nl}name: rounds${rm_nl}model: sonnet${rm_nl}---${rm_nl}/project-drive" "$(round_model_set "---${rm_nl}name: rounds${rm_nl}---${rm_nl}/project-drive" sonnet)"
eq "a task with no frontmatter gets one" "---${rm_nl}model: sonnet${rm_nl}---${rm_nl}/project-drive" "$(round_model_set '/project-drive' sonnet)"
eq "no model named leaves the text as it was" "/project-drive" "$(round_model_set '/project-drive' '')"
eq "the model is read back from the frontmatter only" "sonnet" "$(round_model_read "---${rm_nl}model: sonnet${rm_nl}---${rm_nl}model: opus")"
eq "a body line is not the model" "" "$(round_model_read "---${rm_nl}name: x${rm_nl}---${rm_nl}model: opus")"
eq "a task on the named model is ok" "ok" "$(round_model_check "---${rm_nl}model: sonnet${rm_nl}---" sonnet)"
eq "a task on another model says which" "wrong: opus" "$(round_model_check "---${rm_nl}model: opus${rm_nl}---" sonnet)"
eq "a task naming none says so" "wrong: no model named" "$(round_model_check '/project-drive' sonnet)"
rm_dir=$(mktemp -d); mkdir -p "$rm_dir/.claude"; printf -- '---\nmodel: haiku\n---\n/project-drive\n' > "$rm_dir/task.md"
printf '{"workflowModels": {"round": "haiku", "dispatch": "sonnet"}}\n' > "$rm_dir/.claude/project-drive.json"
eq "the saved choice names the round's model when none was written by hand" "ok: the task runs on haiku" "$(cd "$rm_dir" && sh "$root/scripts/drive/round-model.sh" --check task.md)"
printf '{"roundModel": "opus", "workflowModels": {"round": "haiku", "dispatch": "sonnet"}}\n' > "$rm_dir/.claude/project-drive.json"
eq "a model written by hand wins over the saved choice" "wrong: haiku; the settings name opus" "$(cd "$rm_dir" && sh "$root/scripts/drive/round-model.sh" --check task.md | sed 's/^\(wrong: haiku\).*; the settings name opus/\1; the settings name opus/')"

