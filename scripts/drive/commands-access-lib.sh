#!/bin/sh
# Helpers for the drive's check that an agent it starts can run a build's commands (specs/025-drive-wake, #5347).
# A tick woken under a session whose permissions refuse the package install and the test runners would claim a
# unit, set it In progress, publish the round as started and start an agent that can build nothing. The probe
# runs the same kinds of command by script before anything is claimed. Everything here is pure except
# commands_probe, which runs the commands it is given.
# What the probe cannot see (#6148): the session that plans may run commands while the agents it starts may not. So
# what an agent was refused is kept, for the kind of session it was started from, and read before the next one starts.
# git_bounded comes from git-bounded-lib.sh; this stands in when only this file is sourced.
type git_bounded >/dev/null 2>&1 || git_bounded() { gb_s=$1; shift; if command -v timeout >/dev/null 2>&1; then GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never timeout -k 5 "$gb_s" git "$@"; else GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never git "$@"; fi; }

# commands_probe SECONDS COMMAND...
# Prints "ok" when every command ends cleanly within SECONDS seconds, else "denied" and the first command word that
# did not. Each command is one string run with sh -c, output dropped.
commands_probe() {
  cp_secs=$1; shift
  for cp_cmd in "$@"; do
    if command -v timeout >/dev/null 2>&1; then timeout -k 5 "$cp_secs" sh -c "$cp_cmd" >/dev/null 2>&1; else sh -c "$cp_cmd" >/dev/null 2>&1; fi \
      || { echo "denied ${cp_cmd%% *}"; return 0; }
  done
  echo ok
}

# push_probe SECONDS
# Can a push sign in? Makes one bounded, read-only call to the remote with git itself, from the current checkout
# (COMMANDS_ACCESS_REMOTE names the remote, default origin; no prompt is ever shown). Prints "ok", or "denied push",
# or "denied push-header" when the checkout also holds a stored sign-in header (only its presence is looked at, the
# value is never read out). A checkout with no remote is ok: there is nothing to sign in to.
push_probe() {
  pp_secs=$1; pp_remote=${COMMANDS_ACCESS_REMOTE:-origin}
  git remote get-url "$pp_remote" >/dev/null 2>&1 || { echo ok; return 0; }
  git_bounded "$pp_secs" ls-remote --exit-code "$pp_remote" HEAD >/dev/null 2>&1
  pp_rc=$?
  # 2 is "no such ref": the remote answered and signed us in.
  case $pp_rc in 0|2) echo ok; return 0 ;; esac
  if git config --get-regexp 'extraheader' >/dev/null 2>&1; then echo "denied push-header"; else echo "denied push"; fi
}

# commands_access_report PROBE
# PROBE is commands_probe's answer. Prints "ok" or, when denied, "held:" (the approval's line, plain words), "waits:"
# (the Work tab's line) and "detail:" (the secondary line naming the command that was refused).
commands_access_report() {
  case "$1" in ok*|'') echo ok; return 0 ;; esac
  case "$1" in
    "denied agents")
      echo "held: no agent is started from this kind of session for now, because one started here was refused commands"
      echo "waits: This round's work waits for a session whose agents can run commands; it starts from the next one that can"
      echo "detail: an agent started from a $(commands_session_kind) session was refused commands; nothing was claimed and nothing was set In progress"
      return 0 ;;
    "denied push-header")
      echo "held: no agent can be started from here yet, because pushes are being refused on this computer"
      echo "waits: This round's work waits: pushes are refused on this computer, because the sign-in stored in this folder's Git settings no longer works"
      echo "detail: the remote refused a read-only call while a stored sign-in header is set in this folder's Git settings (its value is not shown); nothing was claimed and nothing was set In progress"
      return 0 ;;
    "denied push")
      echo "held: no agent can be started from here yet, because pushes are being refused on this computer"
      echo "waits: This round's work waits: pushes are refused on this computer, so a build could not be sent back"
      echo "detail: the remote refused a read-only signed call; nothing was claimed and nothing was set In progress"
      return 0 ;;
  esac
  echo "held: no agent can be started from here yet, because this session cannot run a build's commands"
  echo "waits: This round's work needs a session that can run commands; it starts from the next one that can"
  echo "detail: the probe could not run ${1#denied }; nothing was claimed and nothing was set In progress"
}

# commands_session_kind: the kind of session this is, one word. Agents get the permissions of the kind that starts them.
commands_session_kind() {
  if [ -n "${SIPNSHIP_SESSION_KIND:-}" ]; then printf '%s\n' "$SIPNSHIP_SESSION_KIND"
  elif [ "${GITHUB_ACTIONS:-}" = true ]; then echo runner
  else
    csk=${CLAUDE_CODE_ENTRYPOINT:-shell}
    [ "${CLAUDE_CODE_HOST_SCHEDULED_RUN:-}" != 1 ] || csk=$csk-scheduled
    printf '%s\n' "$csk"
  fi
}

# commands_refused_scope WHY: what a release's reason says was refused: "merge" (the claim, the merge, git or every
# shell command), "build" (install, search, test and the like), or nothing when it names no refused command.
commands_refused_scope() {
  crs=$(printf '%s' "$1" | tr '\r\n' '  ' | tr '[:upper:]' '[:lower:]')
  printf '%s' "$crs" | grep -qE "(could not|cannot|can't|unable to) run (any )?(shell )?commands|(refused|denied)[a-z0-9 ,/-]{0,60}command|commands? [a-z ]{0,20}(was|were) (refused|denied)|(was|were) refused (its |the )?(claim|merge|install|test)" || return 0
  if printf '%s' "$crs" | grep -qE '(claim|merge|git|shell|any) '; then echo merge; else echo build; fi
}

# commands_record_file: where the answers are kept, in the main checkout's scratch folder, so an agent in a worktree
# and the session that started it read the same one. COMMANDS_REFUSED_FILE names another (the plugin's own tests).
commands_record_file() {
  if [ -n "${COMMANDS_REFUSED_FILE:-}" ]; then printf '%s\n' "$COMMANDS_REFUSED_FILE"; return 0; fi
  crf=$(git rev-parse --git-common-dir 2>/dev/null)
  case "$crf" in */.git) crf=${crf%/.git} ;; *) crf=. ;; esac
  printf '%s/.scratch/drive/commands-refused.tsv\n' "$crf"
}

# commands_record ok|merge|build [ISSUE]: one line, what an agent of this kind of session could or could not run.
commands_record() {
  cr_f=$(commands_record_file)
  mkdir -p "${cr_f%/*}" 2>/dev/null
  printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$(commands_session_kind)" "$1" "${2:-}" >> "$cr_f" 2>/dev/null || true
}

# commands_agents_state: "ok", "build", "merge" or "unknown" for this kind of session, from the lines of the last day
# day (COMMANDS_REFUSED_TTL seconds). An "ok" clears what came before it; "merge" outweighs "build".
commands_agents_state() {
  cas_f=$(commands_record_file)
  [ -f "$cas_f" ] || { echo unknown; return 0; }
  awk -F'\t' -v k="$(commands_session_kind)" -v now="$(date +%s)" -v ttl="${COMMANDS_REFUSED_TTL:-86400}" '
    $2 == k && now - $1 < ttl { if ($3 == "ok") s = "ok"; else if (s != "merge") s = $3 }
    END { print s == "" ? "unknown" : s }' "$cas_f"
}

# commands_agents_held build|merge: succeeds when an agent needing that is not to be started from this kind of session.
# A refused claim or merge holds both; a refused install or test holds only the agent that builds.
commands_agents_held() {
  [ "${COMMANDS_ACCESS_CHECK:-}" != off ] || return 1
  case "$(commands_agents_state)" in merge) return 0 ;; build) [ "$1" = build ] ;; *) return 1 ;; esac
}

# hold_no_commands GOALS ACCESS
# GOALS are approved goal lines; ACCESS is commands_access_report's output. With access fine the goals print
# unchanged. Otherwise every goal whose agent builds (dispatch, start-next, start-now) is dropped and one "held:"
# line takes its place. A fix (fix, fix-pr) re-runs the change's tests, so it is held like a build (#6476); only goals
# whose whole step is git plumbing (merge-main) still go.
hold_no_commands() {
  case "$2" in ok*|'') printf '%s\n' "$1"; return 0 ;; esac
  hnc_why=$(printf '%s\n' "$2" | sed -n 's/^held: //p' | head -n 1)
  printf '%s\n' "$1" | awk -v why="$hnc_why" '
    /^(dispatch|start-next|start-now|fix|fix-pr) / { held++; next }
    NF > 0 { print }
    END { if (held) print "held: " held " goal(s) not started, " why }'
}

# hold_no_commands_for_builds GOALS HERE
# The approval's one call: when a goal builds (dispatch, start-next, start-now), probe the session once (HERE's
# commands-access.sh) and hold those goals if it cannot run a build's commands; nothing is probed otherwise. A goal
# whose step is a merge is held too where an agent of this kind of session was refused its claim or merge (#6148).
command -v ap_probe_of >/dev/null 2>&1 || ap_probe_of() { sh "$2/$1.sh"; }  # approval-time-lib.sh's runs beside the fitting (#7366)
hold_no_commands_for_builds() {
  hnb=$1
  if printf '%s\n' "$hnb" | grep -qE '^(dispatch|start-next|start-now|fix|fix-pr) '; then
    hnb=$(hold_no_commands "$hnb" "$(ap_probe_of commands-access "$2")")
  fi
  # A fix agent re-runs tests, so where agents of this kind of session were refused them it waits too (#6476).
  if printf '%s\n' "$hnb" | grep -qE '^(fix|fix-pr) ' && commands_agents_held build; then
    hnb=$(printf '%s\n' "$hnb" | awk '
      /^(fix|fix-pr) / { held++; next }
      NF > 0 { print }
      END { print "held: " held " fix(es) not started, a fix has to re-run tests and agents started from this kind of session were refused them" }')
  fi
  if printf '%s\n' "$hnb" | grep -qE '^(merge-main|fix|fix-pr) ' && commands_agents_held merge; then
    hnb=$(printf '%s\n' "$hnb" | awk '
      /^(merge-main|fix|fix-pr) / { held++; next }
      NF > 0 { print }
      END { print "held: " held " goal(s) not started, an agent started from this kind of session was refused its claim or merge" }')
  fi
  printf '%s\n' "$hnb"
}

# hold_agent_lines LINES: what the look would start an agent for (a fix agent owed, a start the builder asked for) is
# removed; what needs no agent (a hold, a refused change's ask, an answer) stays. Prints the lines that stay, then a
# last line "agents-held N" counting the removed ones (#6459).
hold_agent_lines() {
  printf '%s\n' "$1" | awk '
    /^(fix-agent|fix-main|fix-conflict|fix-findings|bring-ahead|fix-replaced|fix-refused|start-next|start-now|send-agent|start-round)( |$)/ { held++; next }
    NF > 0 { print }
    END { print "agents-held " held + 0 }'
}

# hold_agent_work FIX REQUESTS: sets hold_fix and hold_req to what needs no agent, and says once, in one line, how many
# pieces of work wait for a session that can start an agent, a red change owed a fix among them (#6459).
hold_agent_work() {
  haw_a=$(hold_agent_lines "$1"); hold_fix=$(printf '%s\n' "$haw_a" | grep -v '^agents-held ')
  haw_b=$(hold_agent_lines "$2"); hold_req=$(printf '%s\n' "$haw_b" | grep -v '^agents-held ')
  haw_n=$(( $(printf '%s\n' "$haw_a" | sed -n 's/^agents-held //p') + $(printf '%s\n' "$haw_b" | sed -n 's/^agents-held //p') ))
  [ "$haw_n" -eq 0 ] || echo "held: no agent is started from this kind of session for now, because one started here was refused commands; $haw_n piece(s) of work, a red change owed a fix among them, wait for a session that can start one"
  return 0
}
