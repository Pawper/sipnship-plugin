section 'the agent-model check judges the dispatch own fields'
# The hook's real input is the whole event: the session's own model, the tool's name, and the dispatch's fields under
# tool_input. The model, the type, the description and the prompt are the dispatch's, never the session's (#4878).
am_proj=$(mktemp -d)
mkdir -p "$am_proj/.claude" "$am_proj/.scratch"
git -C "$am_proj" init -q
# am_run JSON: the hook's exit code and what it said, run inside a project of its own.
am_run() { printf '%s' "$1" | (cd "$am_proj" && CLAUDE_PROJECT_DIR="$am_proj" sh "$root/hooks/scripts/require-agent-model.sh" 2>&1; echo "exit=$?"); }
# am_event SESSION_MODEL DISPATCH_FIELDS: the real shape, the session's model first, the dispatch's fields in tool_input.
am_event() { printf '{"session_id":"s1","transcript_path":"/x/t.jsonl","cwd":"/x","permission_mode":"auto","hook_event_name":"PreToolUse","model":"%s","tool_name":"Agent","tool_input":{%s},"tool_use_id":"tu1"}' "$1" "$2"; }

am_hard='"description":"Design the watering schedule","subagent_type":"general-purpose","prompt":"Design and implement the watering schedule for the rooftop beds."'
am_look='"description":"Find the parser","subagent_type":"Explore","prompt":"Find which file parses dates and report the path."'

eq "a hard task dispatched on sonnet passes, whatever model the session runs" "exit=0" "$(am_run "$(am_event claude-fable-5-2 "$am_hard,\"model\":\"sonnet\"")")"
eq "a hard task dispatched on opus passes" "exit=0" "$(am_run "$(am_event claude-fable-5-2 "$am_hard,\"model\":\"opus\"")")"
eq "a hard task dispatched on haiku, lighter than the hook would pick, passes" "exit=0" "$(am_run "$(am_event claude-fable-5-2 "$am_hard,\"model\":\"haiku\"")")"
eq "a lookup dispatched on haiku passes when the session runs a heavier model" "exit=0" "$(am_run "$(am_event claude-opus-5-5 "$am_look,\"model\":\"haiku\"")")"
eq "a hard task with no model is refused, naming opus and that none was set" "1 1 exit=2" "$(am_run "$(am_event claude-sonnet-5-5 "$am_hard")" | awk '/no model was set/ { a = 1 } /pass `model: opus`/ { b = 1 } /^exit=/ { e = $0 } END { print a + 0, b + 0, e }')"
am_out=$(am_run "$(am_event claude-fable-5-2 "$am_look,\"model\":\"opus\"")")
eq "a lookup dispatched on opus is refused, and the refusal names opus, never the session's model" "1 0 exit=2" "$(printf '%s\n' "$am_out" | awk '/model `opus` is heavier than it needs/ { a = 1 } /fable/ { b = 1 } /^exit=/ { e = $0 } END { print a + 0, b + 0, e }')"
eq "and it says what to pass instead" "1" "$(printf '%s\n' "$am_out" | grep -c 'pass `model: haiku`')"
eq "a dispatch whose own text names a model in its prompt is judged by its model field" "exit=0" "$(am_run "$(am_event claude-fable-5-2 '"description":"Summarize the notes","subagent_type":"general-purpose","prompt":"Summarize the notes. Say \"model\": \"opus\" is heavy.","model":"sonnet"')")"
eq "the same input with no tool_input (the flat shape older callers send) is still judged" "exit=2" "$(am_run '{"tool_name":"Agent","subagent_type":"Explore","description":"Find x","prompt":"Find x","model":"opus"}' | tail -n 1)"
am_wf=$(printf '{"model":"claude-fable-5-2","tool_name":"Workflow","tool_input":{"script":"agent(\\"find it\\", {label: \\"a\\"})","model":"sonnet"}}')
eq "a workflow's script is read from its tool_input and still refused when a call sets no model" "1 exit=2" "$(am_run "$am_wf" | awk '/set no model/ { a = 1 } /^exit=/ { e = $0 } END { print a + 0, e }')"
eq "brace and quote inside the dispatch's text do not end its fields early" "exit=0" "$(am_run "$(am_event claude-fable-5-2 '"description":"Fix the } brace","subagent_type":"general-purpose","prompt":"a \"quoted } text\" with { braces","model":"sonnet"')")"
