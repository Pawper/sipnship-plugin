#!/bin/sh
# After a landing: whether anything that ships changed, the release
# workflows, and the deploy. Sourced by scripts/ci/merge-queue.sh; functions only.
[ -f "$here/queue/overlaps.sh" ] && . "$here/queue/overlaps.sh"
[ ! -f "$here/queue/ahead-blocks.sh" ] || . "$here/queue/ahead-blocks.sh"

# ships_since FROM TO: "skip" when nothing that ships changed between the
# two commits, by the Deploy workflow's own rule. The one ask every deploy
# decision makes: the drain's end and a "Deploy now" request alike.
ships_since() { sh "$here/deploy-gate.sh" --ships "$1" "$2" 2>/dev/null; }

# start_releases WHY: the release workflows listed in .claude/deploy.json,
# each started once, unless "releaseOn" is "ask" and WHY is a landing, or
# the workflow is turned off. A turned-off release is a decision, not an
# error: one project holds releases until its owner says go, and the queue
# once tried to start both after an unrelated merge.
start_releases() {
  sr_cfg=$(cat .claude/deploy.json 2>/dev/null)
  sr_on=$(release_on "$sr_cfg")
  for sr_f in $(release_workflows "$sr_cfg"); do
    sr_state=$(gh api "repos/{owner}/{repo}/actions/workflows/$sr_f" --jq .state 2>/dev/null) || sr_state=""
    sr_why=$(release_hold "$sr_state" "$sr_on" "$1")
    if [ -n "$sr_why" ]; then say "release held: $sr_f $sr_why"; continue; fi
    gh_write api -X POST "repos/{owner}/{repo}/actions/workflows/$sr_f/dispatches" -f ref="$base" >/dev/null 2>&1 \
      && say "Started the release workflow $sr_f." || say "Could not start $sr_f; run it from the Actions tab."
  done
}

# start_as_sipnship GH_ARGS...: one workflow start made as SipNShip's own app, with a token that may only start
# workflows (queue-landing-token.sh dispatch). gh_write (queue/state.sh) tries it first for every start the queue
# makes: Deploy, the release workflows, its checks and its own next run. Fails, saying nothing, when the run has no
# identity token, SipNShip hands none out or GitHub refuses it; the queue's write token is then used, as before.
# The token is never printed.
start_as_sipnship() {
  [ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ] && [ -f "${here:-scripts/ci}/queue-landing-token.sh" ] || return 1
  sa_t=$(sh "${here:-scripts/ci}/queue-landing-token.sh" dispatch 2>/dev/null) && [ -n "$sa_t" ] || return 1
  GH_TOKEN=$sa_t gh "$@"
}

# deploy_start: starts the Deploy workflow on the base. Fails when no sign-in could start it.
deploy_start() {
  gh_write api -X POST "repos/{owner}/{repo}/actions/workflows/deploy.yml/dispatches" -f ref="$base" >/dev/null 2>&1
}

# tag_releases BEGIN_SHA END_SHA: after a landing, each merge commit on
# main between the two that moved the version in QUEUE_RELEASE_TAG_FILE
# (default plugin/package.json) gets the tag QUEUE_RELEASE_TAG_PREFIX plus
# that version (default "plugin-v"), pushed with the queue's write token so
# the release workflow on that tag starts. Only where a workflow runs on such
# a tag. A tag that already exists is said and left alone; a refused push is
# said, and the landing stands.
tag_releases() {
  tr_file=${QUEUE_RELEASE_TAG_FILE:-plugin/package.json}; tr_prefix=${QUEUE_RELEASE_TAG_PREFIX:-plugin-v}
  [ "$(release_tag_wanted "$(cat .github/workflows/*.yml 2>/dev/null)" "$tr_prefix")" = yes ] || return 0
  gitb fetch -q origin "$base" 2>/dev/null || true
  for tr_c in $(gitb rev-list --first-parent --reverse "$1..$2" 2>/dev/null); do
    tr_tag=$(release_tag "$(gitb show "$tr_c^1:$tr_file" 2>/dev/null)" "$(gitb show "$tr_c:$tr_file" 2>/dev/null)" "$tr_prefix")
    [ -n "$tr_tag" ] || continue
    if [ -n "$(gitb ls-remote origin "refs/tags/$tr_tag" 2>/dev/null)" ]; then say "release: $tr_tag is already tagged; left as it is."; continue; fi
    tag_push "$tr_tag" "$tr_c"
  done
}

# tag_push TAG COMMIT: push one release tag over REST with the write token, and say what happened. Ends 0.
tag_push() {
  if gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/tags/$1" -f sha="$2" >/dev/null 2>"$flaky_dir/tag.err"; then
    say "release: tagged $1 on $(printf '%s' "$2" | cut -c1-7), which starts its release workflow."
  elif grep -q 'already exists' "$flaky_dir/tag.err" 2>/dev/null; then
    say "release: $1 is already tagged; left as it is."
  else
    say "release: could not push the tag $1 on $(printf '%s' "$2" | cut -c1-7) ($(head -n 1 "$flaky_dir/tag.err" 2>/dev/null)); push it by hand: git tag $1 $2 && git push origin $1"
  fi
}

# release_not_published_say: "Landed, not published" while a release that failed to publish is still open (an open issue
# labeled release-red, opened by the release workflow), so a landing never reads as a release that reached its readers (#3231).
release_not_published_say() {
  rn_n=$(gh api "repos/{owner}/{repo}/issues?labels=release-red&state=open&per_page=1" --jq '.[0].number // ""' 2>/dev/null | tr -d '\r')
  [ -z "$rn_n" ] || say "release: Landed, not published; the last release did not reach the public repository (issue #$rn_n), and the next one carries everything since."
}

# release_blocks PR [DIR]: why a change that moves the release version in
# QUEUE_RELEASE_TAG_FILE may not land (release_refusal, queue/rules-deploy.sh),
# or nothing. A change is a release only when it moves the version itself,
# from its merge base with main: one merely behind the last release once read
# as releasing the older number and was refused two drains running. Its
# version is read on its head; main's on main, or in DIR, the
# batch being built, so a second release in one batch is checked against the
# first; the newest release tag from the remote. Only where a workflow runs on
# QUEUE_RELEASE_TAG_PREFIX tags. A version that cannot be read blocks nothing.
release_blocks() {
  rb_file=${QUEUE_RELEASE_TAG_FILE:-plugin/package.json}; rb_prefix=${QUEUE_RELEASE_TAG_PREFIX:-plugin-v}
  [ -f "$rb_file" ] && [ "$(release_tag_wanted "$(cat .github/workflows/*.yml 2>/dev/null)" "$rb_prefix")" = yes ] || return 0
  rb_head=$(pr_field "$1" 2)
  # A head the batch checkout already holds, whose version file is the same from its merge base with main, moves no release:
  # three REST reads are not needed to say so (#4334).
  rb_loc=$(gitb rev-parse -q --verify "refs/queue/pr-$1^{commit}" 2>/dev/null || true)
  if [ -n "$rb_loc" ] && [ "$rb_loc" = "$rb_head" ] && gitb diff --quiet "origin/$base...$rb_head" -- "$rb_file" 2>/dev/null; then return 0; fi
  rb_pr=$(package_version "$(gh api "repos/{owner}/{repo}/contents/$rb_file?ref=$rb_head" --jq '.content | @base64d' 2>/dev/null)")
  rb_mb=$(gh api "repos/{owner}/{repo}/compare/$base...$rb_head" --jq '.merge_base_commit.sha' 2>/dev/null | tr -d '\r')
  [ -n "$rb_mb" ] || return 0
  rb_was=$(package_version "$(gh api "repos/{owner}/{repo}/contents/$rb_file?ref=$rb_mb" --jq '.content | @base64d' 2>/dev/null)")
  [ -n "$rb_pr" ] && [ "$rb_pr" != "$rb_was" ] || return 0
  if [ -n "${2:-}" ]; then rb_main=$(package_version "$(gitb -C "$2" show "HEAD:$rb_file" 2>/dev/null)")
  else rb_main=$(package_version "$(gh api "repos/{owner}/{repo}/contents/$rb_file?ref=$base" --jq '.content | @base64d' 2>/dev/null)"); fi
  [ -n "$rb_pr" ] && [ -n "$rb_main" ] && [ "$rb_pr" != "$rb_main" ] || return 0
  rb_tag=$(version_max $(gitb ls-remote --tags origin "refs/tags/$rb_prefix*" 2>/dev/null | sed "s#.*refs/tags/$rb_prefix##; s#\^{}##"))
  release_refusal "$rb_pr" "$rb_main" "$rb_tag"
}

# deploy_runs_for COMMIT: how many Deploy runs for COMMIT are waiting or running; nothing when GitHub could not
# be read. Done is read from what is live (refs/deploy/production), never from a run that ended well: a timed run
# that only said it had nothing to do ends well too, and once took the place of the real deploy. Ends 0 either way.
deploy_runs_for() {
  gh api "repos/{owner}/{repo}/actions/workflows/deploy.yml/runs?head_sha=$1&per_page=20" --jq '[.workflow_runs[] | select(.status == "queued" or .status == "in_progress" or .status == "waiting" or .status == "pending")] | length' 2>/dev/null | tr -dc '0-9'
  return 0
}

# deploy_tries_for COMMIT: how many Deploy runs started for COMMIT (by the queue or by a person) reached the
# deploy and failed (a run that was cancelled or stepped aside is not a try); nothing when GitHub could not be read. Ends 0 either way.
deploy_tries_for() {
  gh api "repos/{owner}/{repo}/actions/workflows/deploy.yml/runs?head_sha=$1&event=workflow_dispatch&per_page=20" --jq '[.workflow_runs[] | select(.status == "completed" and (.conclusion == "failure" or .conclusion == "timed_out"))] | length' 2>/dev/null | tr -dc '0-9'
  return 0
}

# deploy_retry_due COMMIT: "yes" when COMMIT, main's head, has landed but is not live, something that ships
# changed since what is live, and the queue is the one that starts this project's deploys; nothing otherwise.
# A deploy that failed, was cancelled or never started (a drain that ended early) is then started again at the
# next drain's end, with nothing new landed: nothing else starts it again. Ends 0 either way.
deploy_retry_due() {
  [ -n "${1:-}" ] && [ -f .claude/deploy.json ] && [ -f .github/workflows/deploy.yml ] || return 0
  grep -q '"runner"\|"vercel"' .claude/deploy.json 2>/dev/null || return 0
  dr_live=$(gitb ls-remote origin refs/deploy/production 2>/dev/null | cut -f1)
  [ -n "$dr_live" ] && [ "$dr_live" != "$1" ] || return 0
  git cat-file -e "$dr_live^{commit}" 2>/dev/null || return 0
  [ "$(ships_since "$dr_live" "$1")" != skip ] || return 0
  echo yes
}

# deploy_landed: inside a drain, the deploy for what has just landed starts now, before the drain goes on to
# prove the next changes: it once started at the drain's end, 22 minutes after a fix landed. Nothing is done until
# main has moved past what this drain last looked at (d_seen), and only where a Deploy workflow is the way live;
# elsewhere the drain's end does what it did. Another green change never holds this one (QUEUE_DEPLOY_NO_WAIT);
# the interval and a red main still do. Ends 0.
deploy_landed() {
  [ -n "${d_seen:-}" ] && [ -f .github/workflows/deploy.yml ] && grep -q '"runner"\|"vercel"' .claude/deploy.json 2>/dev/null || return 0
  dl_head=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1 || true)
  [ -n "$dl_head" ] && [ "$dl_head" != "$d_seen" ] || return 0
  QUEUE_DEPLOY_NO_WAIT=1; deploy_if_due "$d_seen"; QUEUE_DEPLOY_NO_WAIT=""
  d_seen=$dl_head
  return 0
}

# Defined before the drain, which calls it at its end: defined after it,
# the drain ended "deploy_if_due: command not found" (exit 127) every time.
# deploy_if_due BEGIN_SHA: after a landing, the same in every mode. When main
# moved since BEGIN_SHA and the project deploys on a schedule, start the
# Deploy workflow now rather than at the next hour; the guard path deploys
# from Git by itself. Release channels (store uploads, test distributions)
# follow Deploy; where no Deploy run starts them, the ones listed under
# "releases" in .claude/deploy.json are started here, once. A --serial
# run once ended "queue done" with no deploy started: only the drain did this.
deploy_if_due() {
  d_end=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1)
  d_retry=""
  if [ "$d_end" = "$1" ]; then
    # Nothing merged this time; but a landed commit whose deploy did not finish is started again (deploy_retry_due).
    d_retry=$(deploy_retry_due "$d_end")
    [ -n "$d_retry" ] || { say "Nothing merged, so nothing to deploy."; return 0; }
  else
    # A landing that moved the plugin's version is tagged before any deploy
    # gate, so a held deploy never holds a release.
    tag_releases "$1" "$d_end"
    release_not_published_say
  fi
  [ -f .claude/deploy.json ] || { say "No .claude/deploy.json; main deploys on its own."; return 0; }
  # The gate: no other green pull request waiting, and the interval passed.
  # A pull request this drain tried and left open never holds it, and the
  # hold is bounded by the drains in a row that held it (a repository
  # variable) and by QUEUE_DEPLOY_MAX_HOLD.
  # A rushed landing's deploy already started for this very main: nothing more to start (queue/rush-levels.sh),
  # by the same count as any second start below, so a rushed deploy that failed is started again here.
  d_rushed=$(cat "$flaky_dir/rush.deployed" 2>/dev/null || true)
  if [ -n "$d_end" ] && [ "$d_end" = "$d_rushed" ]; then
    d_refused=$(deploy_rush_refusal "$d_end" "$d_rushed" "$(deploy_runs_for "$d_end")")
    if [ -n "$d_refused" ]; then say "$d_refused"; return 0; fi
  fi
  d_held=$(gh api "repos/{owner}/{repo}/actions/variables/QUEUE_DEPLOY_HELD" --jq .value 2>/dev/null | tr -dc '0-9'); d_held=${d_held:-0}
  # A rushed landing (QUEUE_DEPLOY_RUSH) deploys at once: neither the interval nor another green change holds it.
  if [ -n "${QUEUE_DEPLOY_RUSH:-}" ]; then gate="deploy: due now, for the rushed change(s)$(printf ' #%s' $QUEUE_DEPLOY_RUSH); the interval and other green changes do not hold it"
  elif gate=$(QUEUE_DEPLOY_SKIP="${tried:-}" QUEUE_DEPLOY_HELD_DRAINS="$d_held" QUEUE_DEPLOY_NO_WAIT="${QUEUE_DEPLOY_NO_WAIT:-}" sh "$here/deploy-gate.sh" "$base" 2>/dev/null); then
    [ "$d_held" = 0 ] || set_repo_var QUEUE_DEPLOY_HELD 0 || true
    rm -f "$flaky_dir/deploy-gate.tsv" 2>/dev/null || true
  else
    case "$gate" in *"green PR"*) set_repo_var QUEUE_DEPLOY_HELD "$((d_held + 1))" || true ;; esac
    # The reading the Queue tab shows (#4901): the first change the gate names, with when it was written; publish-state.sh sends it.
    dg_n=$(printf '%s' "$gate" | grep -o '#[0-9][0-9]*' | head -n 1 | tr -d '#')
    if [ -n "$dg_n" ]; then printf 'holding\t%s\t%s\n' "$(date +%s)" "$dg_n" > "$flaky_dir/deploy-gate.tsv" 2>/dev/null || true; else rm -f "$flaky_dir/deploy-gate.tsv" 2>/dev/null || true; fi
    say "${gate:-deploy: held} (the Deploy workflow's own dispatch in Actions forces one)"; return 0
  fi
  # Nothing that ships changed since the last deploy (or since this run
  # began, when none is recorded): start nothing. A template sync that
  # touched only scripts/ci and workflows once started a web build and two
  # Android builds. A later landing that ships deploys everything since.
  gitb fetch -q origin "$base" 2>/dev/null || true
  d_from=$(gitb ls-remote origin refs/deploy/production 2>/dev/null | cut -f1)
  if [ -z "$d_from" ] || ! git cat-file -e "$d_from^{commit}" 2>/dev/null; then d_from=$1; fi
  if [ "$(ships_since "$d_from" "$d_end")" = skip ]; then
    say "deploy: skipped, nothing that ships changed since $(printf "%s" "$d_from" | cut -c1-7) ($(skip_rule_said))"
    return 0
  fi
  # One landing, one deploy: a Deploy run for this commit that is waiting,
  # running means a second start would only take a machine to find the work
  # already done (done is what is live, read above). Said in the log, never
  # started. A run that ended without making it live does not count, so a
  # retry still goes, up to QUEUE_DEPLOY_TRIES runs started for one commit.
  d_started=$(deploy_runs_for "$d_end")
  d_refused=$(deploy_refusal "$d_end" "$d_started")
  if [ -n "$d_refused" ]; then say "$d_refused"; return 0; fi
  if [ -n "$d_retry" ]; then
    d_refused=$(deploy_retry_refusal "$d_end" "$(deploy_tries_for "$d_end")")
    if [ -n "$d_refused" ]; then say "$d_refused"; return 0; fi
    say "deploy: $(printf '%s' "$d_end" | cut -c1-7) landed but is not live, and no Deploy run for it is going; starting it again."
  fi
  say "$gate"
  if [ -f .github/workflows/deploy.yml ] && grep -q '"runner"\|"vercel"' .claude/deploy.json 2>/dev/null; then
    # A project that shows a build id (scripts/ci/build-id.sh) gets it named
    # here, so the line matches what Settings will show.
    d_build=""; if [ -f scripts/ci/build-id.sh ]; then d_build=$(sh scripts/ci/build-id.sh "$d_end" 2>/dev/null | head -n 1); fi
    deploy_start && { deploy_started=$(date +%s); say "Started the Deploy workflow for what was merged${d_build:+, build $d_build}."; } || say "$(deploy_refused_message "$base")"
    return 0
  fi
  say "This project deploys from Git (the guard path) or has no Deploy workflow; main deploys on its own."
  start_releases landing
}

# requests_deploy_now ID BY: "Deploy now", inside the current drain. The
# person's word stands in for the interval and the green-others wait, as
# the Deploy workflow's own manual dispatch does; the gate's "nothing that
# ships changed" rule still holds. Started once; later ticks read its run.
requests_deploy_now() {
  dn_mark="$flaky_dir/requests.deploy-$1"
  # Started by another drain, on another machine: its marker is a ref on
  # GitHub, so this one reads the run's result instead of starting a second.
  if ! grep -qx "$1" "$flaky_dir/requests.after" 2>/dev/null; then
    dn_ref=$(gh api "repos/{owner}/{repo}/git/matching-refs/queue/deploy-$1-" --jq '.[0].ref // empty' 2>/dev/null | tr -d '\r')
    if [ -n "$dn_ref" ]; then printf '%s\n' "${dn_ref##*-}" > "$dn_mark"; printf '%s\n' "$1" >> "$flaky_dir/requests.after"; fi
  fi
  if grep -qx "$1" "$flaky_dir/requests.after" 2>/dev/null; then
    dn_since=$(cat "$dn_mark" 2>/dev/null)
    dn_run=$(gh api "repos/{owner}/{repo}/actions/workflows/deploy.yml/runs?event=workflow_dispatch&per_page=1&created=>=$(iso_utc "${dn_since:-0}")" --jq '.workflow_runs[0] | "\(.status)\t\(.conclusion // "")"' 2>/dev/null | tr -d '\r')
    dn_out=$(deploy_run_outcome "${dn_run%%	*}" "${dn_run#*	}")
    [ -z "$dn_out" ] || requests_answer "$1" deploy-now 0 "$dn_out"
    return 0
  fi
  gitb fetch -q origin "$base" 2>/dev/null || true
  dn_end=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1)
  dn_from=$(gitb ls-remote origin refs/deploy/production 2>/dev/null | cut -f1)
  if [ -n "$dn_from" ] && { [ "$dn_from" = "$dn_end" ] || [ "$(ships_since "$dn_from" "$dn_end")" = skip ]; }; then
    requests_answer "$1" deploy-now 0 nothing-to-deploy
    return 0
  fi
  if [ ! -f .github/workflows/deploy.yml ]; then
    say "request: deploy-now: this project has no Deploy workflow; main deploys on its own."
    requests_answer "$1" deploy-now 0 nothing-to-deploy
    return 0
  fi
  # One landing, one deploy, by the count every other start uses (deploy_refusal): a run started for this commit that
  # is still waiting or building answers the ask, and the later looks read its result.
  dn_going=$(gh api "repos/{owner}/{repo}/actions/workflows/deploy.yml/runs?head_sha=$dn_end&event=workflow_dispatch&per_page=20" --jq '[.workflow_runs[] | select(.status == "queued" or .status == "in_progress" or .status == "waiting" or .status == "pending") | .created_at | fromdateiso8601] | min // empty' 2>/dev/null | tr -dc '0-9')
  printf '%s\n' "${dn_going:-$(date +%s)}" > "$dn_mark"
  gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/deploy-$1-$(cat "$dn_mark")" -f sha="$dn_end" >/dev/null 2>&1 || true
  if [ -n "$dn_going" ]; then
    say "$(deploy_refusal "$dn_end" 1)"
    requests_answer "$1" deploy-now 0 deploying
  elif deploy_start; then
    say "Started the Deploy workflow now, as $2 asked."
    requests_answer "$1" deploy-now 0 deploying
  else
    say "$(deploy_refused_message "$base")"
    requests_answer "$1" deploy-now 0 deploy-failed
  fi
  return 0
}
