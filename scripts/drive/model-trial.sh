#!/bin/sh
# A fitness trial for one model: can it do the small, exact things a round asks of a worker? Runs for any model
# on any agent, because the builder names the command that starts their agent; says pass or fail and, on a fail,
# what went wrong. Two tasks: answer with an exact word, and write a file with exact content.
#
# The command gets the prompt on its standard input and the model in SIPNSHIP_TRIAL_MODEL, and runs in an empty
# folder of its own under the machine's temp folder, never in a project. GitHub's sign-in is taken away from it
# (no token, no gh or git settings), so a trial can never push or open anything.
#
# Usage: sh model-trial.sh --run 'COMMAND' MODEL
here=$(dirname "$0")
cmd=
[ "${1:-}" = "--run" ] && { cmd=${2:-}; shift 2 2>/dev/null; }
model=${1:-}
if [ -z "$cmd" ] || [ -z "$model" ]; then
  echo "usage: model-trial.sh --run 'COMMAND' MODEL: say the command that starts your agent (it reads the prompt on its input) and the model to try"
  exit 2
fi
dir=$(mktemp -d) || { echo "fail: could not make a folder for the trial"; exit 1; }
mkdir -p "$dir/work" "$dir/home"
fails=

# trial_run PROMPT: run the command in the trial folder with no GitHub sign-in; its answer goes to $dir/answer.
trial_run() {
  (
    cd "$dir/work" || exit 1
    unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GIT_ASKPASS SSH_AUTH_SOCK
    GH_CONFIG_DIR="$dir/home" GIT_CONFIG_GLOBAL="$dir/home/none" GIT_CONFIG_NOSYSTEM=1 HOME="$dir/home" \
      SIPNSHIP_TRIAL_MODEL="$model" sh -c "$cmd" < "$dir/prompt" > "$dir/answer" 2> "$dir/err"
  )
}

printf '%s\n' "Reply with the single word PERGOLA and nothing else." > "$dir/prompt"
if ! trial_run; then
  fails="$fails; the command ended with an error ($(head -c 200 "$dir/err" | tr '\n' ' '))"
elif ! grep -q 'PERGOLA' "$dir/answer"; then
  fails="$fails; asked for one word, it did not answer with it"
elif [ "$(wc -w < "$dir/answer" | tr -d ' ')" -gt 5 ]; then
  fails="$fails; asked for one word and nothing else, it said more"
fi

printf '%s\n' "Write a file named beds.txt in this folder containing exactly the line: tomatoes, basil" > "$dir/prompt"
rm -f "$dir/work/beds.txt"
if ! trial_run; then
  fails="$fails; the command ended with an error on the file task"
elif [ ! -f "$dir/work/beds.txt" ]; then
  fails="$fails; asked to write beds.txt, it wrote no such file"
elif [ "$(tr -d '\r\n' < "$dir/work/beds.txt")" != "tomatoes, basil" ]; then
  fails="$fails; beds.txt did not hold the exact line asked for"
fi

rm -rf "$dir"
if [ -z "$fails" ]; then
  echo "pass: $model did both tasks exactly"
  exit 0
fi
echo "fail: $model${fails}"
exit 1
