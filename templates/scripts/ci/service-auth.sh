#!/bin/sh
# How the queue signs in to the SipNShip service. Sourced by publish-state.sh
# and queue/requests.sh; functions only.
#
# service_sign_in sets sv_token and sv_id (the repository's numeric GitHub id)
# and returns 0, or returns 1 when there is no way to sign in:
#   1. In a workflow with `id-token: write`, GitHub's own identity token for
#      this run, asked for with the audience https://sipnship.dev. No secret
#      is pasted anywhere; the token is short-lived, so it is asked for again
#      at each use and never kept.
#   2. On a machine, the token `npx sipnship connect --repo` kept in
#      ~/.sipnship/tokens.json (or $SIPNSHIP_HOME).
#   SIPNSHIP_REPO_TOKEN and SIPNSHIP_REPO_ID, when set, win: a local override.
SERVICE_AUDIENCE="https://sipnship.dev"
service_sign_in() {
  sv_token=${SIPNSHIP_REPO_TOKEN:-}; sv_id=${SIPNSHIP_REPO_ID:-}
  if [ -z "$sv_token" ] && [ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ] && [ -n "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ] && command -v curl >/dev/null 2>&1; then
    sv_token=$(printf 'Authorization: Bearer %s\n' "$ACTIONS_ID_TOKEN_REQUEST_TOKEN" | curl -s --max-time 5 -H @- "${ACTIONS_ID_TOKEN_REQUEST_URL}&audience=$SERVICE_AUDIENCE" 2>/dev/null | sed -n 's/.*"value":"\([^"]*\)".*/\1/p' | head -n 1)
    [ -n "$sv_id" ] || sv_id=${GITHUB_REPOSITORY_ID:-}
  fi
  if [ -z "$sv_token" ] && command -v node >/dev/null 2>&1; then
    sv_repo=$(git remote get-url origin 2>/dev/null | tr -d '\r' | sed -n 's#.*github\.com[:/]\([^/]*\)/\([^/]*\)$#\1/\2#p' | sed 's/\.git$//')
    sv_pair=$(node -e '
      const fs = require("fs"), path = require("path"), os = require("os");
      const home = process.env.SIPNSHIP_HOME || path.join(os.homedir(), ".sipnship");
      try {
        const repos = JSON.parse(fs.readFileSync(path.join(home, "tokens.json"), "utf8")).repos || {};
        for (const [id, e] of Object.entries(repos)) if (e && String(e.fullName).toLowerCase() === process.argv[1].toLowerCase()) { process.stdout.write(id + "\t" + e.token); break; }
      } catch {}' "$sv_repo" 2>/dev/null)
    if [ -n "$sv_pair" ]; then sv_id=${sv_pair%%	*}; sv_token=${sv_pair#*	}; fi
  fi
  [ -n "$sv_token" ] || return 1
  [ -n "$sv_id" ] || { sv_id=$(gh api "repos/{owner}/{repo}" --jq .id 2>/dev/null | tr -d '\r'); }
  [ -n "$sv_id" ] || return 1
  command -v curl >/dev/null 2>&1
}

# Why a call to the service fell back, in plain words: curl's exit, the status, and the service's own sentence.
service_why() {  # CURL_EXIT STATUS ANSWER
  case "$1" in 28) echo "it did not answer in time"; return 0 ;; esac
  case "$2" in
    ''|000) echo "it could not be reached" ;;
    *) sw_say=$(printf '%s' "$3" | sed -n 's/.*"say":"\([^"]*\)".*/\1/p' | head -n 1)
       echo "it answered $2${sw_say:+: ${sw_say%.}}" ;;
  esac
}

# A call that timed out, or died after it was sent, may still have opened the issue: look before opening a second.
# Prints NUMBER<tab>URL of an issue with this title opened in the last five minutes.
service_made_issue() {  # TITLE CURL_EXIT STATUS
  case "$2:$3" in 28:*|52:*|56:*|*:502|*:503|*:504|*:524) ;; *) return 1 ;; esac
  [ "$2" != 28 ] || sleep "${SIPNSHIP_SETTLE:-5}"
  sm_found=$(SM_TITLE=$1 gh api "repos/{owner}/{repo}/issues?state=all&sort=created&direction=desc&per_page=10" \
    --jq '[.[] | select(.pull_request == null and .title == env.SM_TITLE and (now - (.created_at | fromdateiso8601)) < 300)][0] // empty | "\(.number)\t\(.html_url)"' 2>/dev/null | tr -d '\r')
  [ -n "$sm_found" ] && printf '%s\n' "$sm_found"
}
