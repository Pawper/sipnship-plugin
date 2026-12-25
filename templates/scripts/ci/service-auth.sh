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
#
# A workflow that runs in every project, connected or not, sets
# SIPNSHIP_CONNECTED_CHECK: road 1 is then taken only where the project shows
# it is connected, so one that is not asks for no token and sends nothing.
SERVICE_AUDIENCE="https://sipnship.dev"
# Yes when the repository variable SIPNSHIP_CONNECTED says so ("no" says the opposite), else when SipNShip's own
# app has opened an issue or a pull request here: one read of GitHub, nothing sent to the service. A read that
# fails or finds nothing is "not connected", and is asked again at the next sign-in.
service_project_connected() {
  case "${SIPNSHIP_CONNECTED:-}" in yes) return 0 ;; no) return 1 ;; esac
  [ -n "${SIPNSHIP_CONNECTED_CHECK:-}" ] || return 0
  sc_repo=${GITHUB_REPOSITORY:-'{owner}/{repo}'}
  sc_first=$(gh api "repos/$sc_repo/issues?creator=sipnship%5Bbot%5D&state=all&per_page=1" --jq '.[0].number' 2>/dev/null | tr -d '\r')
  case "$sc_first" in ''|*[!0-9]*) return 1 ;; esac
  SIPNSHIP_CONNECTED=yes; export SIPNSHIP_CONNECTED
}
service_sign_in() {
  sv_token=${SIPNSHIP_REPO_TOKEN:-}; sv_id=${SIPNSHIP_REPO_ID:-}
  if [ -z "$sv_token" ] && [ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ] && [ -n "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ] && command -v curl >/dev/null 2>&1 && service_project_connected; then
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
# Prints NUMBER<tab>URL of an issue with this title opened in the last five minutes. The look is made twice, SIPNSHIP_SETTLE
# seconds after a timeout (5) and again twice that later (10): the service can open the issue after the call was given up on, and
# GitHub's list can trail a new issue by a moment. What it cannot cover is a service that opens it later than that; only a key the
# service honours once would (the look is not a lock). The choosing is done here, in node, on the list as GitHub answers it, so a
# test can stand in for the list.
service_made_issue() {  # TITLE CURL_EXIT STATUS
  case "$2:$3" in 28:*|52:*|56:*|*:502|*:503|*:504|*:524) ;; *) return 1 ;; esac
  command -v node >/dev/null 2>&1 || return 1
  sm_pause=${SIPNSHIP_SETTLE:-5}
  [ "$2" != 28 ] || sleep "$sm_pause"
  sm_try=0
  while [ "$sm_try" -lt 2 ]; do
    sm_list=$(gh api "repos/{owner}/{repo}/issues?state=all&sort=created&direction=desc&per_page=10" 2>/dev/null) || sm_list=
    sm_found=$(printf '%s' "$sm_list" | SM_TITLE=$1 node -e '
      let s = ""; process.stdin.on("data", (d) => { s += d; }).on("end", () => {
        try {
          const t = String(process.env.SM_TITLE || "").trim();
          const hit = JSON.parse(s).find((i) => i && !i.pull_request && String(i.title || "").trim() === t && (Date.now() - Date.parse(i.created_at)) < 300000);
          if (hit) process.stdout.write(hit.number + "\t" + hit.html_url + "\n");
        } catch { /* not a list: nothing found */ }
      });' 2>/dev/null | tr -d '\r')
    if [ -n "$sm_found" ]; then printf '%s\n' "$sm_found"; return 0; fi
    sm_try=$((sm_try + 1))
    [ "$sm_try" -ge 2 ] || sleep $((sm_pause * 2))
  done
  return 1
}

# #4915: the reason a call fell back, as one word to group by, from the same facts service_why reads.
service_reason() {  # CURL_EXIT STATUS
  case "$1" in 28) echo timeout; return 0 ;; esac
  case "$2" in
    ''|000) echo unreachable ;;
    401|403) echo signed-out ;;
    429) echo rate-limit ;;
    413) echo too-long ;;
    409|502|503|504|524) echo busy ;;
    *) echo other ;;
  esac
}

# A refusal a second try can pass: a timeout, a rate limit, a service busy or briefly down, a sign-in gap.
service_retryable() {  # CURL_EXIT STATUS
  case "$(service_reason "$1" "$2")" in timeout|rate-limit|busy|signed-out|unreachable) return 0 ;; *) return 1 ;; esac
}

# Where fallbacks are counted: inside the checkout's git folder, shared by every worktree; never a file in the working folder.
service_fallback_log() {
  sf_dir=$(git rev-parse --git-common-dir 2>/dev/null | tr -d '\r')
  [ -n "${SIPNSHIP_FALLBACK_LOG:-}" ] && { echo "$SIPNSHIP_FALLBACK_LOG"; return 0; }
  [ -n "$sf_dir" ] && [ -d "$sf_dir" ] || return 1
  echo "$sf_dir/sipnship-fallbacks.log"
}

# One line per thing posted with the builder's own sign-in after the service refused it: time, kind, reason.
service_note_fallback() {  # KIND REASON
  sn_file=$(service_fallback_log) || return 0
  printf '%s\t%s\t%s\n' "$(date +%s)" "$1" "$2" >> "$sn_file" 2>/dev/null || true
}
