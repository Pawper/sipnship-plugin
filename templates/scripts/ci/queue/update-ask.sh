#!/bin/sh
# Spec 048, "What needs a person": an update leaves a file the builder changed as it is, and asks once, in one issue
# labeled update-ask and waiting on the builder, whether to take the release's changes into it. The rest of the update
# goes ahead without the answer. Sourced by update.sh.

# update_ask_files LOG COPY: the files the sync's report (LOG) says were changed here and so were left, one a line.
# A file COPY keeps different on purpose, with its reason (scripts/ci/template-exceptions.txt), is not asked about.
update_ask_files() {
  ua_kept=""
  [ ! -f "$2/scripts/ci/template-exceptions.txt" ] || ua_kept=$(tr -d '\r' < "$2/scripts/ci/template-exceptions.txt" | awk -F' [|] ' '!/^[ \t]*#/ && NF > 1 { gsub(/^[ \t]+|[ \t]+$/, "", $1); print $1 }')
  tr -d '\r' < "$1" | sed -n 's/^  differs:  \([^ ]*\) (edited here.*/\1/p' | while read -r ua_p; do
    printf '%s\n' "$ua_kept" | grep -qxF -- "$ua_p" || printf '%s\n' "$ua_p"
  done
}

# update_ask_text FILES: the ask, in the words the dashboard shows.
update_ask_text() {
  printf 'The newest SipNShip release has its own version of something you had changed yourself, so yours was left exactly as it is. The rest of the update goes ahead without it.\n\n'
  printf '%s\n' "$1" | sed 's/.*/- `&`/'
  printf '\nShould your project take the new changes into your version?\n\n'
  printf '1. Combine them: your agent adds what is new to your version, keeps what you changed and shows it to you as a change. Recommended. You stay current and lose none of your work.\n'
  printf '2. Keep yours: nothing changes, and you are not asked about these again.\n'
}

# update_ask_body FILES: the issue's description, for the agent that acts on the answer. The marked lines say which
# files were asked about.
update_ask_body() {
  printf 'Touches: %s\n\n' "$(printf '%s' "$1" | tr '\n' ' ' | sed 's/ *$//')"
  printf 'An update to a newer SipNShip release left these files as they are, since this project changed them.\n\n'
  printf 'If the answer is to combine them: for each file, run the SipNShip plugin'"'"'s sync with `--take-plugin-copy PATH`, read the result, and open one pull request that closes this issue.\n'
  printf 'If the answer is to keep them: close this issue with a comment saying so.\n\n'
  printf '%s\n' "$1" | sed 's/.*/<!-- sipnship-update-ask & -->/'
}

# update_ask REPO LOG COPY: files one ask for the files not asked about before. The calls use the workflow's own token
# (ACTIONS_TOKEN), which may write issues. Anything that cannot be done is said, and the update goes on.
update_ask() {
  ua_files=$(update_ask_files "$2" "$3")
  [ -n "$ua_files" ] || return 0
  ua_asked=$(GH_TOKEN=${ACTIONS_TOKEN:-${GH_TOKEN:-}} gh api "repos/$1/issues?labels=update-ask&state=all&per_page=100" --jq '.[].body' </dev/null 2>/dev/null) || { echo "Earlier questions about your own changes could not be read, so none was asked."; return 0; }
  ua_new=$(printf '%s\n' "$ua_files" | while read -r ua_p; do
    printf '%s\n' "$ua_asked" | tr -d '\r' | grep -qxF -- "<!-- sipnship-update-ask $ua_p -->" || printf '%s\n' "$ua_p"
  done)
  [ -n "$ua_new" ] || return 0
  . "$(dirname "$0")/../lib.sh"
  ua_form=$(GH_TOKEN=${ACTIONS_TOKEN:-${GH_TOKEN:-}} GH_REPO=$1 project_label_form </dev/null)
  ua_n=$(GH_TOKEN=${ACTIONS_TOKEN:-${GH_TOKEN:-}} gh api -X POST "repos/$1/issues" -f title="Choose what to do with your own changes" -f body="$(update_ask_body "$ua_new")" -f "labels[]=update-ask" --jq .number </dev/null 2>/dev/null) || { echo "The question about your own changes could not be filed."; return 0; }
  # The ask is posted just before the issue is set to waiting. One that cannot be finished is closed and loses its
  # label, so the next release asks again.
  if GH_TOKEN=${ACTIONS_TOKEN:-${GH_TOKEN:-}} gh api -X POST "repos/$1/issues/$ua_n/comments" -f body="$(update_ask_text "$ua_new")" </dev/null >/dev/null 2>&1 &&
    GH_TOKEN=${ACTIONS_TOKEN:-${GH_TOKEN:-}} gh api -X POST "repos/$1/issues/$ua_n/labels" -f "labels[]=$(state_label waiting-on-owner "$ua_form")" </dev/null >/dev/null 2>&1; then
    echo "Issue $ua_n asks what to do with your own changes."
  else
    GH_TOKEN=${ACTIONS_TOKEN:-${GH_TOKEN:-}} gh api -X PATCH "repos/$1/issues/$ua_n" -f state=closed -F "labels[]" </dev/null >/dev/null 2>&1
    echo "The question about your own changes could not be finished on issue $ua_n."
  fi
}
