# The nightly audit's look, sourced by its step in .github/workflows/audit.yml so it runs in the step's own
# shell (-eo pipefail). A file of its own because GitHub refuses a whole workflow whose step, with any
# ${{ }} in it, passes 21000 characters; scripts/ci/workflows-check.mjs refuses such a step.
# The step gives it: GH_TOKEN, GH_REPO, DEFAULT_BRANCH and the settings named in the step's env.

. scripts/ci/lib.sh
. scripts/ci/self-issue-lib.sh

# One list read for both the missing States and the repeated titles (#3899).
listed=$(gh issue list --state open --limit 500 --json number,labels,title \
  --jq '.[] | "\(.number)\t\([.labels[].name] | join(","))\t\(.title)"' | tr -d '\r')
issues=$(printf '%s\n' "$listed" | awk -F'\t' 'NF { print $1 " " $2 }')
missing=$(issues_without_state "$issues")
repeats=$(repeated_titles "$(printf '%s\n' "$listed" | awk -F'\t' 'NF >= 3 { print $1 "\t" $3 }')")
[ -z "$repeats" ] || repeats=$(printf 'Open issues with the same title:\n%s' "$repeats")

since=$(date -u -d '1 day ago' +%Y-%m-%d 2>/dev/null || date -u -v-1d +%Y-%m-%d)
merged=$(gh pr list --state merged --search "merged:>=$since" --limit 100 --json number,body \
  --jq '.[] | "\(.number) \(.body | gsub("\n"; " "))"')
stale=""
printf '%s\n' "$merged" | while IFS= read -r line; do
  [ -n "$line" ] || continue
  pr=${line%% *}
  for n in $(closed_refs "$line"); do
    labels=$(gh issue view "$n" --json state,labels --jq 'select(.state == "OPEN") | [.labels[].name] | join(",")' 2>/dev/null || true)
    if [ "$(state_slug "$(state_label_in "$labels")")" = ready ]; then printf '%s %s\n' "$pr" "$n"; fi
  done
done > stale.txt
stale=$(cat stale.txt)

[ ! -f scripts/ci/gate.sh ] || sh scripts/ci/gate.sh close-misread >/dev/null 2>&1 || true # a note that misread a green main is closed before it is counted
red=$(gh issue list --label ci-red --state open --limit 20 --json number --jq '.[].number')

# Branches left on the remote after their pull request ended. The
# audit runs here and cannot see folders on anyone's machine, so
# this is the half of the worktree check it can do; the session
# brief and scripts/worktrees.sh audit do the local half.
ended=$(gh pr list --state closed --limit 300 --json headRefName --jq '.[].headRefName' | sort -u)
remote=$(git ls-remote --heads origin | sed 's#.*refs/heads/##')
branches=$(ended_remote_branches "$remote" "$ended" "$DEFAULT_BRANCH")

# Deploys: the scheduled path's last run and recorded commit, or,
# for the guard path, the commit Vercel reports in production.
deploy=""
if [ -f .claude/deploy.json ] && [ -f scripts/ci/deploy-health.sh ]; then
  . scripts/ci/deploy-lib.sh
  target=$(deploy_target "$(cat .claude/deploy.json)")
  last=""
  # A host's own build guard has no Deploy run of ours to read; its failures are the host's.
  grep -q '"guard"' .claude/deploy.json || last=$(gh run list --workflow deploy.yml --limit 1 --json databaseId,conclusion --jq '.[0] | "\(.databaseId) \(.conclusion // "")"' 2>/dev/null || true)
  last_run=${last#* }
  # The build-on-runner job and the Vercel API exist only for a
  # Vercel project; any other target skips both.
  if [ "$target" = vercel ] && [ "$last_run" = success ] && [ -n "${last%% *}" ]; then
    fell=$(gh run view "${last%% *}" --json jobs --jq '[.jobs[] | select(.name == "build-on-runner" and .conclusion == "failure")] | length' 2>/dev/null || echo 0)
    [ "${fell:-0}" = 0 ] || last_run=fellback
  fi
  in_prod=""
  if [ "$target" = vercel ] && grep -q '"guard"' .claude/deploy.json && [ -n "$VERCEL_TOKEN" ] && [ -n "$VERCEL_PROJECT_ID" ]; then
    in_prod=$(curl -s -H "Authorization: Bearer $VERCEL_TOKEN" "https://api.vercel.com/v6/deployments?projectId=$VERCEL_PROJECT_ID&teamId=$VERCEL_ORG_ID&target=production&state=READY&limit=1" \
      | sed -n 's/.*"githubCommitSha":"\([0-9a-f]*\)".*/\1/p' | head -n 1)
  fi
  deploy=$(sh scripts/ci/deploy-health.sh "$in_prod" "$last_run")
fi

# Serial merges: more than two within an hour means pull requests
# that were ready together landed alone, each with its own CI run
# and deploy. The queue writes the reason into the merge title.
serial=""
if [ -f scripts/ci/batch-lib.sh ]; then
  . scripts/ci/batch-lib.sh
  serial=$(serial_bursts "$(git log --first-parent --since='1 day ago' --format='%ct%x09%s' "origin/$DEFAULT_BRANCH" 2>/dev/null)")
fi

# A workflow that fails every time, or that passed before its last change and fails since.
breaks=""
if [ -f scripts/ci/workflow-breaks.sh ]; then
  breaks=$(sh scripts/ci/workflow-breaks.sh "$DEFAULT_BRANCH" | sed 's/^/- /')
fi

# The runner line on, with its order not able to go back to GitHub if SipNShip stopped; nothing while it is off.
runnerline=""
if [ -f scripts/ci/line-audit.sh ]; then
  runnerline=$(GH_REPO="$GH_REPO" sh scripts/ci/line-audit.sh)
fi

# The scheduled queue drain fired late or skipped by GitHub.
late=""
if [ -f scripts/ci/drain-late.sh ]; then
  late=$(sh scripts/ci/drain-late.sh | sed 's/^/- /')
fi

. scripts/ci/nightly-audit-runners.sh

# What the runner's machine is quietly collecting: a Temp folder that
# only grows, kernel memory held for its files, and shells left running
# for more than a day.
hygiene=""
if [ -f scripts/ci/machine-upkeep.sh ]; then
  hygiene=$(sh scripts/ci/machine-upkeep.sh | sed 's/^/- /')
fi

# A scheduled gate on main that failed before its test jobs existed:
# GitHub shows no failed step and the red-main job needs the test
# jobs, so nothing else says it. Twice in a row opens (or adds to)
# the red-main issue.
gate=""
if [ -f scripts/ci/gate.sh ]; then
  gate=$(sh scripts/ci/gate.sh early-red | sed 's/^/- /')
  if [ -n "$gate" ] && [ "$(sh scripts/ci/gate.sh early-red-count)" -ge 2 ]; then
    open=$(gh api "repos/$GH_REPO/issues?labels=ci-red&state=open&per_page=1" --jq '.[0].number // ""')
    if [ -z "$open" ]; then
      self_issue_say main-red "main is red" "Main's gate ended red before its tests started twice in a row, so nothing has checked main. Read the last scheduled runs of the CI workflow." ci-red state:ready >/dev/null
    else
      gh api "repos/$GH_REPO/issues/$open/comments" -f body="Main's gate again ended red before its tests started." >/dev/null
    fi
  fi
fi

# An issue waits on you only with an ask you can answer: the hook refuses it in
# a session; this names any that reached the owner another way.
asks=""
if [ -f scripts/ci/ask-audit.sh ]; then
  asks=$(sh scripts/ci/ask-audit.sh | sed 's/^/- /')
  [ -z "$asks" ] || asks=$(printf 'Issues waiting on you with no question on them, or one you could not answer as written:\n%s' "$asks")
  voice=$(sh scripts/ci/ask-audit.sh --voice | sed 's/^/- /')
  [ -z "$voice" ] || asks=$(printf '%s\n\nAsks and hold notes an agent wrote that went out under a person, not as SipNShip:\n%s' "$asks" "$voice" | sed '/./,$!d')
fi

# A job with no line in .github/jobs.txt shows on the dashboard as a check
# its workflow does not explain; this names each one.
jobs=""
if [ -f scripts/ci/jobs-audit.sh ]; then
  jobs=$(sh scripts/ci/jobs-audit.sh | sed "s/^/- /")
  [ -z "$jobs" ] || jobs=$(printf "Jobs with no line in .github/jobs.txt saying what they are for:\n%s" "$jobs")
fi

# An issue is In progress only while something is working on it: one
# quiet for two hours with no open pull request is stuck, whatever
# missed the event that should have put it back to Ready.
idle=""
if [ -f scripts/ci/in-progress-audit.sh ]; then
  idle=$(sh scripts/ci/in-progress-audit.sh | sed 's/^/- /')
  [ -z "$idle" ] || idle=$(printf 'Issues In progress with nothing working on them:\n%s' "$idle")
fi

# A Ready issue two rounds in a row built nothing on, with what the last agent said (#5364).
emptyrounds=$([ ! -f scripts/ci/empty-rounds-audit.sh ] || sh scripts/ci/empty-rounds-audit.sh)

# The drive's plan publishes its proposed round every time it looks: one over an hour
# old while ready work waits is a missed publish, said here.
looks=""
if [ -f scripts/ci/proposal-audit.sh ]; then
  looks=$(sh scripts/ci/proposal-audit.sh | sed 's/^/- /')
fi

# A change whose issue waits on the owner is the owner's read; without queue:hold the
# queue could merge it unread, and the drive would count it as a running round.
unheld=""
if [ -f scripts/ci/waiting-hold-audit.sh ]; then
  unheld=$(sh scripts/ci/waiting-hold-audit.sh | sed 's/^/- /')
  [ -z "$unheld" ] || unheld=$(printf 'Pull requests whose issue waits on you, with no hold:\n%s' "$unheld")
fi

# A held change's question lives as a comment on the issue it closes (spec 024): one
# that closes none has nowhere for its question to live, and two that close the same
# issue leave the second usually replacing the first.
heldissue=""
if [ -f scripts/ci/held-change-audit.sh ]; then
  heldissue=$(sh scripts/ci/held-change-audit.sh | sed 's/^/- /')
  [ -z "$heldissue" ] || heldissue=$(printf 'Held changes with nowhere for their question to live:\n%s' "$heldissue")
fi

# A green change that is not held and has not landed in half an hour: the queue lands one
# within minutes, so a drain missed it and nothing retried (#2398).
greenstuck=""
if [ -f scripts/ci/green-stuck-audit.sh ]; then
  greenstuck=$(sh scripts/ci/green-stuck-audit.sh | sed 's/^/- /')
  [ -z "$greenstuck" ] || greenstuck=$(printf 'Green changes that did not land:\n%s' "$greenstuck")
fi

# A closed issue that still carries a State: closing takes the label off in the
# same step, so one left with it is a close that missed, and the drive reads it
# as work outstanding.
closedstate=""
if [ -f scripts/ci/closed-state-audit.sh ]; then
  closedstate=$(sh scripts/ci/closed-state-audit.sh | sed 's/^/- /')
  [ -z "$closedstate" ] || closedstate=$(printf 'Closed issues that still carry a State label:\n%s' "$closedstate")
fi

# An issue still held behind the read of a design that has landed or closed: the queue frees
# such a build by itself, so one left holding is a hold whose cause ended (#5072).
stalehold=""
if [ -f scripts/ci/stale-hold-audit.sh ]; then
  stalehold=$(sh scripts/ci/stale-hold-audit.sh | sed 's/^/- /')
  [ -z "$stalehold" ] || stalehold=$(printf 'Issues still held for a design that has landed or closed:\n%s' "$stalehold")
fi

# Open issues whose every "What done looks like" line is built: the drive closes them (#2616).
builtall=""
reports=""
if [ -f scripts/ci/feedback-audit.sh ]; then reports=$(sh scripts/ci/feedback-audit.sh | sed 's/^/- /'); fi
if [ -f scripts/ci/built-audit.sh ]; then
  builtall=$(sh scripts/ci/built-audit.sh | sed 's/^/- /')
  [ -z "$builtall" ] || builtall=$(printf 'Open issues with every line built:\n%s' "$builtall")
fi

# An open change the closes check would fail: it fails the moment someone
# approves it, and looks approved and stuck. Named a night early instead.
closescheck=""
if [ -f scripts/ci/closes-check-audit.sh ]; then
  closescheck=$(sh scripts/ci/closes-check-audit.sh | sed 's/^/- /')
  [ -z "$closescheck" ] || closescheck=$(printf 'Open pull requests the closes check would fail:\n%s' "$closescheck")
fi

# The hours the REST budget reached zero in the last day, and who could have spent it (#2607).
restzero=""
if [ -f scripts/ci/rest-zero-audit.sh ]; then restzero=$(sh scripts/ci/rest-zero-audit.sh | sed "s/^/- /"); fi

# A landing in the last day whose files called for a test part
# (own_run_decide or full_run_decide) that did not pass on its
# head commit: "green" with a needed part skipped is not green.
skipped=""
if [ -f scripts/ci/skipped-parts-audit.sh ]; then
  skipped=$(sh scripts/ci/skipped-parts-audit.sh "$since" | sed 's/^/- /')
  [ -z "$skipped" ] || skipped=$(printf 'Pull requests landed in the last day that skipped a test part their files called for:\n%s' "$skipped")
fi

# Tests that flaked more than once in the last week: a red main the very next run cleared with no fix.
flaky=""
if [ -f scripts/ci/flaky-audit.sh ]; then
  flaky=$(sh scripts/ci/flaky-audit.sh | sed 's/^/- /')
  [ -z "$flaky" ] || flaky=$(printf 'Tests that flaked more than once in the last week:\n%s' "$flaky")
fi

# The stalls the service set right by itself in the last day, and how long each had waited (#2460).
swept=""
if [ -f scripts/ci/stall-sweep-audit.sh ]; then
  swept=$(sh scripts/ci/stall-sweep-audit.sh | sed 's/^/- /')
  if [ -n "$swept" ]; then
    sweptn=$(printf '%s\n' "$swept" | grep -c .)
    swept=$(printf 'The service set %s stalled issue(s) right by itself in the last day:\n%s' "$sweptn" "$swept")
  fi
fi

body=$(audit_comment "$missing" "$stale" "$red" "$branches")
if [ -f scripts/ci/nightly-audit-cost.sh ]; then . scripts/ci/nightly-audit-cost.sh; fi
if [ -n "$swept" ]; then body=$(printf '%s\n\n%s' "$body" "$swept" | sed '/./,$!d'); fi
if [ -n "$flaky" ]; then body=$(printf '%s\n\n%s' "$body" "$flaky" | sed '/./,$!d'); fi
if [ -n "$skipped" ]; then body=$(printf '%s\n\n%s' "$body" "$skipped" | sed '/./,$!d'); fi
if [ -n "$closedstate" ]; then body=$(printf '%s\n\n%s' "$body" "$closedstate" | sed '/./,$!d'); fi
if [ -n "$closescheck" ]; then body=$(printf '%s\n\n%s' "$body" "$closescheck" | sed '/./,$!d'); fi
if [ -n "$stalehold" ]; then body=$(printf '%s\n\n%s' "$body" "$stalehold" | sed '/./,$!d'); fi
if [ -n "$builtall" ]; then body=$(printf '%s\n\n%s' "$body" "$builtall" | sed '/./,$!d'); fi
if [ -n "$unheld" ]; then body=$(printf '%s\n\n%s' "$body" "$unheld" | sed '/./,$!d'); fi
if [ -n "$heldissue" ]; then body=$(printf '%s\n\n%s' "$body" "$heldissue" | sed '/./,$!d'); fi
if [ -n "$greenstuck" ]; then body=$(printf '%s\n\n%s' "$body" "$greenstuck" | sed '/./,$!d'); fi
if [ -n "$restzero" ]; then body=$(printf "%s\n\n%s" "$body" "$restzero" | sed "/./,\$!d"); fi
# The installed plugin copy more than an hour behind the published one, which each round's first step should have updated.
installed=""
if [ -f scripts/ci/installed-copy-audit.sh ]; then installed=$(sh scripts/ci/installed-copy-audit.sh); fi
if [ -n "$installed" ]; then body=$(printf '%s\n\n%s' "$body" "$installed" | sed '/./,$!d'); fi
if [ -n "$idle" ]; then body=$(printf '%s\n\n%s' "$body" "$idle" | sed '/./,$!d'); fi
if [ -n "$looks" ]; then body=$(printf '%s\n\n%s' "$body" "$looks" | sed '/./,$!d'); fi
if [ -n "$asks" ]; then body=$(printf '%s\n\n%s' "$body" "$asks" | sed '/./,$!d'); fi
if [ -n "$reports" ]; then body=$(printf '%s\n\n%s' "$body" "$reports" | sed '/./,$!d'); fi
if [ -n "$jobs" ]; then body=$(printf "%s\n\n%s" "$body" "$jobs" | sed "/./,\$!d"); fi
if [ -n "$runner" ]; then body=$(printf '%s\n\n%s' "$body" "$runner" | sed '/./,$!d'); fi
if [ -n "$serial" ]; then body=$(printf '%s\n\n- %s' "$body" "$serial" | sed '/./,$!d'); fi
if [ -n "$deploy" ]; then body=$(printf '%s\n\n- %s' "$body" "$deploy" | sed '/./,$!d'); fi
if [ -n "$breaks" ]; then body=$(printf '%s\n\n%s' "$body" "$breaks" | sed '/./,$!d'); fi
if [ -n "$late" ]; then body=$(printf '%s\n\n%s' "$body" "$late" | sed '/./,$!d'); fi
if [ -n "$runnerline" ]; then body=$(printf '%s\n\n%s' "$body" "$runnerline" | sed '/./,$!d'); fi
if [ -n "$gate" ]; then body=$(printf "%s\n\n%s" "$body" "$gate" | sed "/./,\$!d"); fi
if [ -n "$hygiene" ]; then body=$(printf '%s\n\n%s' "$body" "$hygiene" | sed '/./,$!d'); fi
# How many comments the apps wrote since yesterday, in this run's log, so a fall (or a climb) in email is seen.
said=$(gh api "repos/{owner}/{repo}/issues/comments?since=${since}T00:00:00Z&per_page=100" --paginate --jq '.[] | select(.user.type == "Bot") | .created_at' 2>/dev/null | awk -v s="$since" '$0 >= s' | grep -c . || true)
echo "New comments by apps since $since: ${said:-unknown}."
if [ -n "$emptyrounds" ]; then body=$(printf '%s\n\n%s' "$body" "$emptyrounds" | sed '/./,$!d'); fi
if [ -n "$repeats" ]; then body=$(printf '%s\n\n%s' "$body" "$repeats" | sed '/./,$!d'); fi
if [ -z "$body" ]; then
  echo "Clean. Nothing to say."
  exit 0
fi
tracking=$(gh issue list --label audit --state open --limit 1 --json number --jq '.[0].number')
if [ -z "$tracking" ]; then
  tracking=$(self_issue_say audit "Audit" "The nightly audit comments here when something is wrong. It says nothing when all is clean." audit "$(state_label parked "$(project_label_form)")")
  tracking=${tracking%% *}
fi
# Through the service as the app where this project is connected,
# so the builder is not the audit's standing issue's own author
# (#2319); the one gh call as before when it is not, or the
# service does not take it.
audit_file=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null || echo "$RUNNER_TEMP/audit-comment.md")
printf '%s\n' "$body" > "$audit_file"
if [ -f scripts/ci/log-post-lib.sh ]; then . scripts/ci/log-post-lib.sh && log_post audit "$tracking" "$audit_file" >/dev/null; else gh issue comment "$tracking" --body "$body"; fi
rm -f "$audit_file" 2>/dev/null || true
echo "Commented on issue $tracking."
