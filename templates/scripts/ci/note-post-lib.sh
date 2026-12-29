#!/bin/sh
# One way a note reaches an ordinary issue or pull request from a CI runner
# (#3324, following #2486's plugin/scripts/drive/note-post-lib.sh, the same
# helper for an agent session, and this project's own log-post-lib.sh for a
# runner's standing-log line). Where the project is connected to the
# service, the note is posted through the service as the app, marked with
# AGENT, so a builder is not its author and GitHub does not email them for
# it. Where it is not, or the service does not take the note, it is posted
# as before (through gh_write when the caller already defines it, so a
# token meant to start follow-on workflows is kept; plain gh otherwise), and
# the next note says so in one line: a note is never lost. Sourced by
# scripts/ci/queue/note-post.sh. Needs curl and node for the service path;
# with either missing it posts as before, silently, as a project with only
# the free plugin always does.
#
# This is a separate copy of plugin/scripts/drive/note-post-lib.sh, not a
# shared file: a CI runner has no plugin installed to source from (no
# $CLAUDE_PLUGIN_ROOT), so the helper the queue uses must live in the
# project's own tree, copied here like every other scripts/ci file.

# note_post_fell_back: "yes" once a note in this run has gone out with the
# runner's own sign-in because the service refused it; the next note then
# carries one line saying so, and this clears. Kept for the one process a
# queue run is, not written to disk: a fresh run says nothing about a run
# before it, which already said so itself when it happened.
note_post_fell_back=no
# note_post_fell_head: the first words of that note, so the line names it (#4247).
note_post_fell_head=

# np_head BODY: the first words a person can see in BODY; a hidden marker
# (an HTML comment) and blank lines are not words. Prints nothing for a note
# with no visible words.
np_head() {
  printf '%s\n' "$1" | sed -e 's/<!--.*-->//' -e 's/\r$//' | awk 'NF { sub(/^[ \t#>*-]+/, ""); gsub(/"/, ""); print substr($0, 1, 60); exit }'
}

# np_say: the one line a later note carries after a fallback, the same words
# as plugin/scripts/drive/app-post-lib.sh's app_fallback_line: it names the
# earlier note by its first words and says only what is true whoever posts
# this one.
np_say() {
  if [ -n "$note_post_fell_head" ]; then
    echo "The earlier note that begins \"$note_post_fell_head\" was posted with your own sign-in, because the service could not be reached."
  else
    echo "An earlier note was posted with your own sign-in, because the service could not be reached."
  fi
}

# note_post AGENT ISSUE BODY
# Posts BODY as one note on ISSUE, marked with AGENT. Prints the link to the
# comment (the gh path) or the issue's own link (the service path); prints
# nothing and returns 1 when neither path took it.
note_post() {
  np_agent=$1; np_issue=$2; np_body=$3
  np_plain=$np_body; np_seen=$(np_head "$np_body")
  # A note with no visible words (only a hidden marker) carries no line: it would be an orphan sentence; the line waits for the next visible note.
  np_carried=no
  if [ "$note_post_fell_back" = yes ] && [ -n "$np_seen" ]; then np_body="$np_body

$(np_say)"; np_carried=yes; fi
  if np_via_service "$np_agent" "$np_issue" "$np_body"; then
    [ "$np_carried" = no ] || note_post_fell_back=no
    echo "https://github.com/$(np_repo)/issues/$np_issue"
    return 0
  fi
  # A call that timed out may have been taken: look before posting it again (#4795).
  if np_found=$(np_look "$np_issue" "$np_body") && [ -n "$np_found" ]; then
    [ "$np_carried" = no ] || note_post_fell_back=no
    echo "$np_found"
    return 0
  fi
  [ -z "$np_service_say" ] || echo "$np_service_say" >&2
  # The note the builder sees is the plain one, never one that says "the app" while it is not.
  if [ -n "$np_seen" ]; then note_post_fell_back=yes; note_post_fell_head=$np_seen; fi
  np_body=$np_plain
  np_gh api -X POST "repos/{owner}/{repo}/issues/$np_issue/comments" -f body="$np_body" --jq .html_url
}

# np_gh ARGS: gh_write when the caller already defines it (merge-queue.sh's
# token meant to start follow-on workflows), else plain gh.
np_gh() {
  if command -v gh_write >/dev/null 2>&1; then gh_write "$@"; else gh "$@"; fi
}

# np_look ISSUE BODY: after a call that may have been taken (a timeout, curl dying after it sent, or a 502, 503, 504 or
# 524), reads the issue's recent comments, one REST read, and prints the link of one made in the last ten minutes that
# holds the same text (#4795). Returns 1 when none does or the read fails: the caller then posts as before. The service
# may still post the note after this look; only a key it honours once would close that.
np_look() {
  case "${np_code:-}" in 201) return 1 ;; 502|503|504|524) ;; *) [ "${np_rc:-0}" != 0 ] || return 1 ;; esac
  command -v node >/dev/null 2>&1 || return 1
  np_since=$(node -e 'process.stdout.write(new Date(Date.now() - 600000).toISOString())' 2>/dev/null) || return 1
  np_gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100&since=$np_since" 2>/dev/null | NP_WANT=$2 node -e '
    let raw = "";
    process.stdin.on("data", (d) => { raw += d; });
    process.stdin.on("end", () => {
      try {
        const want = String(process.env.NP_WANT || "").replace(/\r/g, "").trim();
        const cutoff = Date.now() - 600000;
        for (const c of JSON.parse(raw).reverse()) {
          if (!want || Date.parse(c.updated_at || c.created_at) < cutoff) continue;
          if (String(c.body || "").replace(/\r/g, "").includes(want)) { process.stdout.write(c.html_url); return; }
        }
      } catch {}
    });
  ' 2>/dev/null | grep .
}

# np_repo: this checkout's owner/name, from its origin remote.
np_repo() {
  git remote get-url origin 2>/dev/null | tr -d '\r' | sed -n 's#.*github\.com[:/]\([^/]*\)/\([^/]*\)$#\1/\2#p' | sed 's/\.git$//'
}

# np_via_service AGENT ISSUE BODY
# Posts through the service. Returns 0 when it took the note; returns 1
# with np_service_say empty when this project is not connected (nothing to
# say: the plugin-only path is the normal one), and with np_service_say
# holding the one line to print when it is connected and the call failed.
np_via_service() {
  np_service_say=""; np_rc=0; np_code=
  [ -f scripts/ci/service-auth.sh ] || return 1
  command -v curl >/dev/null 2>&1 || return 1
  command -v node >/dev/null 2>&1 || return 1
  [ -n "${QUEUE_SERVICE_AUTH_LOADED:-}" ] || { . scripts/ci/service-auth.sh; QUEUE_SERVICE_AUTH_LOADED=1; }
  service_sign_in || return 1
  np_file=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null || echo "${TMPDIR:-/tmp}/note-post-$$")
  printf '%s\n' "$3" > "$np_file"
  np_json=$(node -e 'process.stdout.write(JSON.stringify({ issue: Number(process.argv[1]), body: require("fs").readFileSync(process.argv[2], "utf8"), agent: process.argv[3] }))' "$2" "$np_file" "$1" 2>/dev/null)
  rm -f "$np_file" 2>/dev/null || true
  [ -n "$np_json" ] || return 1
  np_rc=0
  np_out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 15 -w '\n%{http_code}' -X POST -H @- -H 'content-type: application/json' --data "$np_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/issue-note" 2>/dev/null) || np_rc=$?
  np_code=$(printf '%s' "$np_out" | tail -n 1 | tr -d '\r')
  [ "$np_code" = 201 ] && return 0
  np_why=; ! command -v service_why >/dev/null 2>&1 || np_why=$(service_why "$np_rc" "$np_code" "$np_out")
  np_service_say="The service did not take the note${np_why:+ ($np_why)}, so it is posted with your own sign-in instead."
  return 1
}
