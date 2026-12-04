section 'the session brief inside its start limit'
# The start hook has 20 seconds. On a busy Windows machine it once took 45
# to 90 and was cancelled at every start, so agents got no brief and the
# dashboard heard nothing. Against a fixture of the rooftop-garden app, with
# a gh that is installed but signed out, it finishes inside 15 seconds; its
# slow lines come from the cache the background read fills, with their age.
sb_fx=$(mktemp -d)
sb_home="$sb_fx/home"; sb_repo="$sb_fx/rooftop-garden"; sb_bin="$sb_fx/bin"
mkdir -p "$sb_home" "$sb_bin" "$sb_repo/.claude" "$sb_repo/scripts/ci" "$sb_repo/logs" "$sb_fx/memory"
printf '#!/bin/sh\nexit 1\n' > "$sb_bin/gh"; chmod +x "$sb_bin/gh"
(
  cd "$sb_repo" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  printf '{ "timezone": "America/Los_Angeles", "queueLogGlob": "logs/merge-queue-*.log", "memoryDir": "%s", "maxLines": 80 }\n' "$sb_fx/memory" > .claude/session-brief.json
  printf '{ "path": "scheduled" }\n' > .claude/deploy.json
  printf '{}\n' > .claude/project-drive.json
  # The slow steps: a deploy check with something to say, and a workflow
  # check that would hold the start for half a minute if the hook ran it.
  printf '#!/bin/sh\necho "Deploys: main has changes waiting 90 minutes that are not in production (the interval is 60); check the Deploy workflow and the runner."\n' > scripts/ci/deploy-health.sh
  printf '#!/bin/sh\ntouch "%s/workflow-check-ran"\nexec sleep 30\n' "$sb_fx" > scripts/ci/workflow-breaks.sh
  cp "$root/templates/scripts/ci/lib.sh" scripts/ci/lib.sh
  printf 'changed\n' > scripts/ci/batch-lib.sh
  printf '10:02 round 1: nothing green\n10:03 queue done\n' > logs/merge-queue-1.log
  printf 'The watering schedule screen waits on review.\nNext: land it, then the seed catalog.\n' > "$sb_fx/memory/handoff-2026-11-02.md"
  for i in 1 2 3; do printf '%s\n' "$i" >> garden.txt; git add -A; git commit -qm "Plant row $i"; done
) >/dev/null 2>&1
sb_run() {
  printf '{"source":"startup","session_id":"garden-1","cwd":"%s"}' "$sb_repo" | \
    PATH="$sb_bin:$PATH" SIPNSHIP_HOME="$sb_home" SIPNSHIP_BRIEF_REFRESH=no CLAUDE_PROJECT_DIR="$sb_repo" bounded 60 sh "$root/hooks/scripts/session-brief.sh" 2>&1
}
# Time is watched here, never gated: the brief's wall clock depends on what
# else the machine is running. What keeps it fast is checked by its output
# and by the slow steps never starting in the hook; the seconds are printed
# against the 15 the hook can spare, with a warning that passes when over.
sb_time() {
  printf 'time  %s: %ss (limit 15s)\n' "$1" "$sb_took"
  if [ "$sb_took" -gt 15 ]; then
    printf 'WARN  %s took %ss, over its limit of 15s (it passes; time is watched on Cost, never gated)\n' "$1" "$sb_took"
  fi
}
sb_t0=$(date +%s); sb_out=$(sb_run); sb_t1=$(date +%s)
sb_took=$((sb_t1 - sb_t0))
sb_time "the brief at a cold start"
eq "the hook started none of its slow steps in the foreground: the 30-second workflow check never began" "no" "$([ -e "$sb_fx/workflow-check-ran" ] && echo yes || echo no)"
eq "it names the last commit" "1" "$(printf '%s\n' "$sb_out" | grep -c ' Plant row 3$')"
eq "it names the queue's last line" "Queue: ran in the last two hours. Last line: 10:03 queue done" "$(printf '%s\n' "$sb_out" | grep '^Queue: ')"
eq "it names the last handoff" "Last handoff (handoff-2026-11-02.md):" "$(printf '%s\n' "$sb_out" | grep '^Last handoff')"
eq "it counts the templates that differ, in one pass" "1" "$(printf '%s\n' "$sb_out" | grep -c "^Templates: 3 of the plugin's scripts here differ")"
eq "a signed-out gh leaves the board unavailable" "Open pull requests: (unavailable)" "$(printf '%s\n' "$sb_out" | grep '^Open pull requests')"
eq "before any background read, the proposal says it is coming" "Proposed next: (being read in the background; the next session start shows it)" "$(printf '%s\n' "$sb_out" | grep '^Proposed next')"
eq "before any background read, no deploy line" "0" "$(printf '%s\n' "$sb_out" | grep -c '^Deploys')"
# The background read, run here in the foreground with a short bound.
sb_common=$(git -C "$sb_repo" rev-parse --path-format=absolute --git-common-dir | tr -d '\r')
sb_cache="$sb_home/brief-cache/$(project_slug "${sb_common%/.git}")"
(cd "$sb_repo" && PATH="$sb_bin:$PATH" SIPNSHIP_HOME="$sb_home" SIPNSHIP_BRIEF_SLOW_BOUND=3 bounded 60 sh "$root/hooks/scripts/session-brief-slow.sh" "$sb_cache") >/dev/null 2>&1
eq "the background read stamps its cache and lets go of its lock" "yes no" "$([ -s "$sb_cache/stamp" ] && echo yes || echo no) $([ -d "$sb_cache/lock" ] && echo yes || echo no)"
[ ! -e "$sb_fx/workflow-check-ran" ] || mv "$sb_fx/workflow-check-ran" "$sb_fx/workflow-check-ran.background"
eq "a step past its bound leaves its line empty" "" "$(cat "$sb_cache/workflow-breaks" 2>/dev/null)"
printf '%s\t%s\n' "$(( $(date +%s) - 7200 ))" "https://github.com/maya/rooftop/issues/3#issuecomment-1" > "$sb_cache/handoff-comment"
sb_t0=$(date +%s); sb_out=$(sb_run); sb_t1=$(date +%s)
sb_took=$((sb_t1 - sb_t0))
eq "the brief shows the handoff comment's time, age and link" "1 1" "$(printf '%s\n' "$sb_out" | grep -c '^Last handoff, on the drive issue: written .* (2 h ago)\. Read it first: https://github.com/maya/rooftop/issues/3#issuecomment-1$') $(printf '%s\n' "$sb_out" | grep -c '^Last handoff (handoff-2026-11-02.md):')"
eq "the handoff skill is named handoff and reaches the script" "1 1" "$(grep -c '^name: handoff$' "$root/skills/handoff/SKILL.md") $(grep -c 'scripts/drive/handoff.sh' "$root/skills/handoff/SKILL.md")"
sb_time "the brief with its cache filled"
eq "with the cache, the workflow check was still never started by the hook" "no" "$([ -e "$sb_fx/workflow-check-ran" ] && echo yes || echo no)"
eq "the cached deploy line says how old it is" "Deploys (as of just now): main has changes waiting 90 minutes that are not in production (the interval is 60); check the Deploy workflow and the runner." "$(printf '%s\n' "$sb_out" | grep '^Deploys')"
eq "with no board read, the proposal is unavailable" "Proposed next: (unavailable)" "$(printf '%s\n' "$sb_out" | grep '^Proposed next')"
eq "the hook starts the background read detached, never waiting on it" "1" "$(grep -c 'nohup sh "$here/session-brief-slow.sh" "$sb_cache" </dev/null >/dev/null 2>&1 &' "$root/hooks/scripts/session-brief.sh")"
# The live app's one line, from the latest Live run that looked (spec 014).
. "$root/hooks/scripts/session-brief-live.sh"
eq "a working app is one line" "Live app: Your app is working. Last looked at 9:13 AM." "$(live_app_line 'Your app is working. Last looked at 9:13 AM.')"
eq "a problem keeps its sentence, on one line" "Live app: Google is refusing the plant-photo checker. Its API is switched off for the project." "$(live_app_line "$(printf 'Google is refusing the plant-photo checker.\r\nIts API is switched off for the project.')")"
eq "no message, no line" "" "$(live_app_line '')"
eq "a long sentence is kept short" "280" "$(live_app_line "$(printf 'x%.0s' $(seq 1 400))" | sed 's/^Live app: //' | tr -d '\n' | wc -c | tr -d ' ')"
sb_live_bin="$sb_fx/live-bin"; mkdir -p "$sb_live_bin"
cat > "$sb_live_bin/gh" <<'GHEOF'
#!/bin/sh
case "$*" in
  *workflows/live.yml/runs*) printf '31\n30\n29\n' ;;
  *runs/31/jobs*|*runs/30/jobs*) ;;
  *runs/29/jobs*) printf '777\n' ;;
  *check-runs/777/annotations*) printf 'The seed catalog is slow for visitors. Its host answers after 9 seconds.\n' ;;
  *) exit 1 ;;
esac
GHEOF
chmod +x "$sb_live_bin/gh"
eq "it walks past runs that did not look, to the latest that did" "Live app: The seed catalog is slow for visitors. Its host answers after 9 seconds." "$(PATH="$sb_live_bin:$PATH" live_app_read)"
eq "a signed-out gh leaves the line out" "" "$(PATH="$sb_bin:$PATH" live_app_read)"
eq "the background read keeps the live line, and the brief prints it with its age" "1 1" "$(grep -c 'session-brief-live.sh' "$root/hooks/scripts/session-brief-slow.sh") $(grep -c 'cached live-app' "$root/hooks/scripts/session-brief-network.sh")"
# How many setup exceptions from the plugin's shipped copies this project holds, and the oldest (#2470).
se_dir=$(mktemp -d)
git init -q -b main "$se_dir"
(
  cd "$se_dir" && git config user.email t@t && git config user.name t
  mkdir -p scripts/ci && printf '# header\none/path | because | none\n' > scripts/ci/template-exceptions.txt
  git add -A && GIT_AUTHOR_DATE='2026-01-02T00:00:00' GIT_COMMITTER_DATE='2026-01-02T00:00:00' git commit -q -m 'add it'
) >/dev/null 2>&1
se_run() { ( cd "$se_dir" && has() { return 0; }; add() { printf '%s\n' "$1"; }; have_git=$1; . "$root/hooks/scripts/session-brief-exceptions.sh" ); }
eq "git unavailable, no line" "" "$(se_run no)"
eq "one exception, singular, with the oldest read from git blame on the file" "This project has 1 setup exception from the plugin's shipped copies (scripts/ci/template-exceptions.txt); the oldest since 2026-01-02." "$(se_run yes)"
eq "the background read keeps the exceptions line, and the brief prints it with its age" "1 1" "$(grep -c 'session-brief-exceptions.sh' "$root/hooks/scripts/session-brief-slow.sh") $(grep -c 'cached exceptions' "$root/hooks/scripts/session-brief-local.sh")"

